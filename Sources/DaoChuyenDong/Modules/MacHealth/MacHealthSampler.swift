import Darwin
import Foundation
import IOKit.ps

enum MemoryPressure {
    case normal, warning, critical
}

struct BatteryReading: Equatable {
    var percent: Int
    var charging: Bool
    var pluggedIn: Bool
    /// Số phút còn lại khi chạy pin; nil nếu đang cắm sạc hoặc macOS chưa ước tính được.
    var minutesLeft: Int?
}

struct MacHealthSnapshot: Equatable {
    /// 0…1; nil ở lần đo đầu tiên (CPU cần hai lần đo để tính).
    var cpu: Double?
    var memoryUsed: UInt64
    var memoryTotal: UInt64
    var pressure: MemoryPressure
    var battery: BatteryReading?
    var diskFree: Int64?
    var diskTotal: Int64?
}

/// Đọc số liệu máy bằng API của macOS (không chạy lệnh ngoài như ps, vm_stat).
/// Công thức RAM giống Spotless Mac để hai app hiện cùng một con số.
struct MacHealthSampler {
    private var lastTicks: [UInt32]?
    private var diskCounter = 0
    private var cachedDisk: (free: Int64?, total: Int64?) = (nil, nil)

    mutating func resetCPU() {
        lastTicks = nil
    }

    mutating func sample() -> MacHealthSnapshot {
        let memory = Self.memory()
        // Dung lượng ổ ít khi đổi nhanh: 5 lần đo mới đọc lại một lần.
        if diskCounter % 5 == 0 {
            cachedDisk = Self.disk()
        }
        diskCounter += 1
        return MacHealthSnapshot(cpu: cpuLoad(),
                                 memoryUsed: memory.used,
                                 memoryTotal: memory.total,
                                 pressure: Self.pressure(),
                                 battery: Self.battery(),
                                 diskFree: cachedDisk.free,
                                 diskTotal: cachedDisk.total)
    }

    // MARK: - CPU

    private mutating func cpuLoad() -> Double? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        // Thứ tự: user, system, idle, nice
        let ticks = [info.cpu_ticks.0, info.cpu_ticks.1, info.cpu_ticks.2, info.cpu_ticks.3]
        defer { lastTicks = ticks }
        guard let last = lastTicks else { return nil }
        let delta = zip(ticks, last).map { Double($0 &- $1) }
        let total = delta.reduce(0, +)
        guard total > 0 else { return nil }
        return (delta[0] + delta[1] + delta[3]) / total
    }

    // MARK: - RAM

    private static func memory() -> (used: UInt64, total: UInt64) {
        let total = ProcessInfo.processInfo.physicalMemory
        var vm = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &vm) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return (0, total) }
        let page = UInt64(max(sysconf(_SC_PAGESIZE), 4096))
        let anonymous = UInt64(vm.internal_page_count) * page
        let purgeable = UInt64(vm.purgeable_count) * page
        let wired = UInt64(vm.wire_count) * page
        let compressed = UInt64(vm.compressor_page_count) * page
        let app = anonymous > purgeable ? anonymous - purgeable : 0
        return (min(total, app + wired + compressed), total)
    }

    private static func pressure() -> MemoryPressure {
        var level: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0 else {
            return .normal
        }
        switch level {
        case 4: return .critical
        case 2: return .warning
        default: return .normal
        }
    }

    // MARK: - Pin

    /// Dùng chung: Giữ máy thức cũng đọc pin để tự tắt khi pin yếu.
    static func battery() -> BatteryReading? {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let listRef = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() else { return nil }
        let sources = listRef as Array
        for source in sources {
            guard let descRef = IOPSGetPowerSourceDescription(blob, source as CFTypeRef)?.takeUnretainedValue(),
                  let desc = descRef as? [String: Any],
                  let current = desc[kIOPSCurrentCapacityKey] as? Int,
                  let maxCapacity = desc[kIOPSMaxCapacityKey] as? Int,
                  maxCapacity > 0 else { continue }
            let charging = desc[kIOPSIsChargingKey] as? Bool ?? false
            let plugged = (desc[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue
            let estimate = IOPSGetTimeRemainingEstimate()
            let minutes: Int? = (!plugged && estimate > 0) ? Int(estimate / 60) : nil
            let percent = Int((Double(current) / Double(maxCapacity) * 100).rounded())
            return BatteryReading(percent: percent, charging: charging, pluggedIn: plugged, minutesLeft: minutes)
        }
        return nil
    }

    // MARK: - Ổ trong

    private static func disk() -> (free: Int64?, total: Int64?) {
        let url = URL(fileURLWithPath: NSHomeDirectory())
        let keys: Set<URLResourceKey> = [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]
        guard let values = try? url.resourceValues(forKeys: keys) else { return (nil, nil) }
        let total = values.volumeTotalCapacity.map { Int64($0) }
        return (values.volumeAvailableCapacityForImportantUsage, total)
    }
}
