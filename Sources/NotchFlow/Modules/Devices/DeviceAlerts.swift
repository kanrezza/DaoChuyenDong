import AppKit
import IOBluetooth
import IOKit.ps

/// Thông báo ngắn ở hai cánh notch khi cắm sạc hoặc kết nối tai nghe, như Dynamic Island trên iPhone.
enum IslandActivity: Equatable {
    case charging(percent: Int, isCharging: Bool)
    case lowBattery(percent: Int)
    case headphones(name: String, icon: String, battery: HeadphoneBattery?)
    /// Camera hoặc micro vừa bật (kèm tên app nếu biết).
    case privacy(camera: Bool, app: String?)

    /// Mỗi cánh rộng bao nhiêu (rộng hơn cánh Pomodoro/nhạc vì có chữ).
    var wingWidth: CGFloat {
        switch self {
        case .charging, .lowBattery: return 80
        case .headphones, .privacy: return 108
        }
    }

    /// Hiện bao lâu rồi thu lại.
    var duration: Double {
        switch self {
        case .charging: return 2.5
        case .privacy: return 3
        case .lowBattery, .headphones: return 3.5
        }
    }
}

struct HeadphoneBattery: Equatable {
    var left: Int?
    var right: Int?
    var single: Int?

    /// Số hiện ra: tai yếu hơn (như iPhone), hoặc pin chung của tai nghe một khối.
    var display: Int? {
        if let left, let right { return min(left, right) }
        return single ?? left ?? right
    }
}

// MARK: - Cắm sạc

/// Theo dõi nguồn điện bằng thông báo của macOS (IOPS): chỉ thức dậy khi pin/nguồn đổi, không hỏi vòng.
@MainActor
final class PowerWatcher {
    var onPluggedIn: ((BatteryReading) -> Void)?
    /// Pin vừa xuống tới 20% hoặc 10% mà chưa cắm sạc.
    var onLowBattery: ((BatteryReading) -> Void)?

    /// Ngưỡng báo pin yếu, từ thấp lên cao.
    private static let lowThresholds = [10, 20]

    private var source: CFRunLoopSource?
    private var wasPluggedIn: Bool?
    /// Ngưỡng đã báo trong lần chạy pin này (cắm sạc thì xoá), để mỗi ngưỡng chỉ báo một lần.
    private var warned: Set<Int> = []

    func start() {
        guard source == nil else { return }
        let reading = MacHealthSampler.battery()
        wasPluggedIn = reading?.pluggedIn
        // Mở app lúc pin đã dưới ngưỡng: coi như đã báo, chỉ báo khi xuống ngưỡng tiếp theo.
        if let reading, !reading.pluggedIn {
            warned = Set(Self.lowThresholds.filter { reading.percent <= $0 })
        }
        let context = Unmanaged.passUnretained(self).toOpaque()
        guard let loopSource = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            let watcher = Unmanaged<PowerWatcher>.fromOpaque(context).takeUnretainedValue()
            Task { @MainActor in
                watcher.powerChanged()
            }
        }, context)?.takeRetainedValue() else {
            NSLog("NotchFlow: không theo dõi được nguồn điện")
            return
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), loopSource, .defaultMode)
        source = loopSource
    }

    func stop() {
        if let source {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .defaultMode)
        }
        source = nil
        wasPluggedIn = nil
        warned = []
    }

    private func powerChanged() {
        guard source != nil, let reading = MacHealthSampler.battery() else { return }
        defer { wasPluggedIn = reading.pluggedIn }
        if reading.pluggedIn {
            warned.removeAll()
            // Chỉ báo lúc vừa cắm (chưa cắm → cắm), không báo mỗi lần % pin nhích.
            if wasPluggedIn == false {
                onPluggedIn?(reading)
            }
            return
        }
        // Chạy pin: vừa chạm ngưỡng nào chưa báo thì báo một lần (tụt thẳng từ 25% xuống 9% cũng chỉ báo một lần).
        if Self.lowThresholds.contains(where: { reading.percent <= $0 && !warned.contains($0) }) {
            warned.formUnion(Self.lowThresholds.filter { reading.percent <= $0 })
            onLowBattery?(reading)
        }
    }
}

// MARK: - Tai nghe Bluetooth

/// Nghe macOS báo có thiết bị Bluetooth kết nối; chỉ quan tâm thiết bị âm thanh (tai nghe, loa).
/// Pin đọc qua thuộc tính riêng của IOBluetoothDevice (có sẵn với AirPods/Beats), kiểm tra trước khi đọc
/// nên thiếu thì chỉ hiện tên, không làm app lỗi.
@MainActor
final class BluetoothWatcher: NSObject {
    /// (tên, biểu tượng, pin nếu đã có)
    var onConnect: ((String, String, HeadphoneBattery?) -> Void)?
    /// Pin đến sau vài giây kể từ lúc kết nối.
    var onBattery: ((String, HeadphoneBattery) -> Void)?

    private var registration: IOBluetoothUserNotification?
    private var startedAt = Date.distantPast

    func start() {
        guard registration == nil else { return }
        startedAt = Date()
        registration = IOBluetoothDevice.register(forConnectNotifications: self,
                                                  selector: #selector(deviceConnected(_:device:)))
    }

    func stop() {
        registration?.unregister()
        registration = nil
    }

    @objc private func deviceConnected(_ notification: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        // Vừa bật lên macOS báo lại cả thiết bị đang kết nối sẵn: bỏ qua mấy giây đầu.
        guard Date().timeIntervalSince(startedAt) > 3 else { return }
        // Lớp thiết bị chính 0x04 = âm thanh/video (tai nghe, loa). Chuột, bàn phím thì thôi.
        guard device.deviceClassMajor == 0x04 else { return }
        let name = device.name ?? "Tai nghe"
        let battery = Self.battery(of: device)
        onConnect?(name, Self.icon(for: name), battery)
        guard battery == nil else { return }
        // Pin thường có sau 1–3 giây: hỏi lại vài lần rồi thôi.
        Task { @MainActor [weak self] in
            for _ in 0..<6 {
                try? await Task.sleep(nanoseconds: 600_000_000)
                if let battery = Self.battery(of: device) {
                    self?.onBattery?(name, battery)
                    return
                }
            }
        }
    }

    private static func battery(of device: IOBluetoothDevice) -> HeadphoneBattery? {
        func read(_ key: String) -> Int? {
            guard device.responds(to: NSSelectorFromString(key)),
                  let value = device.value(forKey: key) as? NSNumber else { return nil }
            let percent = value.intValue
            return percent > 0 ? percent : nil
        }
        let battery = HeadphoneBattery(left: read("batteryPercentLeft"),
                                       right: read("batteryPercentRight"),
                                       single: read("batteryPercentSingle"))
        return battery.display == nil ? nil : battery
    }

    private static func icon(for name: String) -> String {
        let lower = name.lowercased()
        if lower.contains("airpods max") { return "airpodsmax" }
        if lower.contains("airpods pro") { return "airpodspro" }
        if lower.contains("airpods") { return "airpods" }
        if lower.contains("beats") { return "beats.headphones" }
        return "headphones"
    }
}
