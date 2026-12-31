import AppKit
import DiskArbitration
import IOKit

/// Ổ cắm ngoài (SSD, ổ USB, thẻ nhớ): báo trên notch khi cắm vào hay tháo ra, kèm tốc độ kết nối thật.
/// Chỉ thức dậy khi macOS báo có ổ được gắn hay tháo. Không mở file nào trên ổ: tên và dung lượng lấy từ
/// DiskArbitration và statfs (như lệnh df), chuẩn kết nối lấy từ IORegistry.
@MainActor
final class DriveWatcher: NSObject {
    struct Drive: Equatable {
        let name: String
        let url: URL
        let connection: Connection
        let totalBytes: Int64?
        let freeBytes: Int64?
        let isSolidState: Bool

        /// SSD mà chỉ chạy chuẩn USB 2.0 trở xuống: thường do cáp hay cổng, chép file sẽ chậm hơn nhiều lần.
        var isSlowerThanItCouldBe: Bool {
            if case let .usb(code) = connection, isSolidState, code > 0, code <= 3 {
                return true
            }
            return false
        }
    }

    enum Connection: Equatable {
        /// Mã tốc độ USB của macOS (USBSpeed): 1 = 12 Mb/s, 2 = 1,5 Mb/s, 3 = 480 Mb/s, 4 = 5 Gb/s,
        /// 5 = 10 Gb/s, 6 = 20 Gb/s; 0 = không rõ.
        case usb(code: Int)
        /// Ổ NVMe qua Thunderbolt/USB4 hay PCIe: thế hệ PCIe và số làn đang chạy.
        case pcie(generation: Int, lanes: Int, thunderbolt: Bool)
        case sdCard
        case unknown

        /// Chữ hiện trên notch, ví dụ "USB 10 Gb/s", "Thunderbolt · PCIe Gen3 ×4 (~32 Gb/s)".
        var label: String? {
            switch self {
            case let .usb(code):
                switch code {
                case 1: return "USB 1.1 · 12 Mb/s"
                case 2: return "USB 1.0 · 1,5 Mb/s"
                case 3: return "USB 2.0 · 480 Mb/s"
                case 4: return "USB 5 Gb/s"
                case 5: return "USB 10 Gb/s"
                case 6: return "USB 20 Gb/s"
                default: return "USB"
                }
            case let .pcie(generation, lanes, thunderbolt):
                let prefix = thunderbolt ? "Thunderbolt · " : ""
                guard generation > 0, lanes > 0 else { return thunderbolt ? "Thunderbolt" : "PCIe" }
                if let total = Self.approximateGbps(generation: generation, lanes: lanes) {
                    return "\(prefix)PCIe Gen\(generation) ×\(lanes) (~\(total) Gb/s)"
                }
                return "\(prefix)PCIe Gen\(generation) ×\(lanes)"
            case .sdCard:
                return "Thẻ nhớ SD"
            case .unknown:
                return nil
            }
        }

        /// Nhãn ngắn cho ô Máy ở trang Chính, ví dụ "10 Gb/s".
        var shortLabel: String {
            switch self {
            case let .usb(code):
                switch code {
                case 1: return "12 Mb/s"
                case 2: return "1,5 Mb/s"
                case 3: return "480 Mb/s"
                case 4: return "5 Gb/s"
                case 5: return "10 Gb/s"
                case 6: return "20 Gb/s"
                default: return "USB"
                }
            case let .pcie(generation, lanes, thunderbolt):
                if let total = Self.approximateGbps(generation: generation, lanes: lanes) {
                    return "~\(total) Gb/s"
                }
                return thunderbolt ? "Thunderbolt" : "PCIe"
            case .sdCard:
                return "Thẻ SD"
            case .unknown:
                return "Ổ ngoài"
            }
        }

        /// Băng thông gần đúng của đường PCIe: GT/s mỗi làn × số làn × hiệu suất mã hoá
        /// (8b/10b tới Gen2, 128b/130b từ Gen3).
        static func approximateGbps(generation: Int, lanes: Int) -> Int? {
            let perLane: [Int: Double] = [1: 2.0, 2: 4.0, 3: 7.88, 4: 15.75, 5: 31.5]
            guard lanes > 0, let rate = perLane[generation] else { return nil }
            return Int((rate * Double(lanes)).rounded())
        }
    }

    var onMount: ((Drive) -> Void)?
    var onUnmount: ((String) -> Void)?
    /// Danh sách ổ ngoài đang gắn đổi (cho ô Máy ở trang Chính).
    var onChange: (([Drive]) -> Void)?

    /// Ổ ngoài đang gắn, ổ cắm sau cùng đứng cuối.
    private(set) var drives: [Drive] = [] {
        didSet { onChange?(drives) }
    }

    private let session = DASessionCreate(kCFAllocatorDefault)
    /// Ổ đã báo lúc cắm (đường dẫn → tên), để chỉ báo tháo đúng những ổ đó.
    private var announced: [String: String] = [:]
    private var running = false

    func start() {
        guard !running else { return }
        running = true
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(self, selector: #selector(mounted(_:)), name: NSWorkspace.didMountNotification, object: nil)
        center.addObserver(self, selector: #selector(unmounted(_:)), name: NSWorkspace.didUnmountNotification, object: nil)
        // Ổ đã cắm từ trước khi bật: không báo, chỉ ghi nhận để ô Máy hiện tốc độ (và báo khi tháo).
        let volumes = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil,
                                                            options: [.skipHiddenVolumes]) ?? []
        let existing = volumes.compactMap { inspect($0) }
        for drive in existing {
            announced[drive.url.path] = drive.name
        }
        drives = existing
    }

    func stop() {
        guard running else { return }
        running = false
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        announced = [:]
        drives = []
    }

    @objc private func mounted(_ notification: Notification) {
        guard let url = notification.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL else { return }
        let name = notification.userInfo?[NSWorkspace.localizedVolumeNameUserInfoKey] as? String
        guard let drive = inspect(url, name: name) else { return }
        announced[url.path] = drive.name
        drives = drives.filter { $0.url.path != url.path } + [drive]
        onMount?(drive)
    }

    @objc private func unmounted(_ notification: Notification) {
        guard let url = notification.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL,
              let name = announced.removeValue(forKey: url.path) else { return }
        drives = drives.filter { $0.url.path != url.path }
        onUnmount?(name)
    }

    // MARK: - Đọc thông tin ổ

    /// Thông tin một ổ đang gắn; nil nếu không phải ổ cắm ngoài (ổ trong, file .dmg, ổ mạng…).
    func inspect(_ url: URL, name: String? = nil) -> Drive? {
        guard let session,
              let disk = DADiskCreateFromVolumePath(kCFAllocatorDefault, session, url as CFURL) else { return nil }
        let description = DADiskCopyDescription(disk) as? [String: Any] ?? [:]
        let media = DADiskCopyIOMedia(disk)
        guard media != 0 else { return nil }
        defer { IOObjectRelease(media) }
        let found = Self.walk(from: media)
        let protocolName = description[kDADiskDescriptionDeviceProtocolKey as String] as? String
        let isInternal = description[kDADiskDescriptionDeviceInternalKey as String] as? Bool
        var connection = found.connection
        var external = found.external
        if case .unknown = connection, protocolName == "Secure Digital" {
            connection = .sdCard
            external = true
        }
        // Dự phòng khi cây IORegistry không cho biết gì: DiskArbitration báo đây là ổ ngoài thật (không phải ổ ảo).
        if !external, isInternal == false, let protocolName,
           !["Disk Image", "Virtual Interface", "File"].contains(protocolName) {
            external = true
            if case .unknown = connection {
                switch protocolName {
                case "USB": connection = .usb(code: 0)
                case "Thunderbolt": connection = .pcie(generation: 0, lanes: 0, thunderbolt: true)
                default: break
                }
            }
        }
        guard external, !found.diskImage else { return nil }

        let volumeName = name
            ?? description[kDADiskDescriptionVolumeNameKey as String] as? String
            ?? url.lastPathComponent
        var total: Int64?
        var free: Int64?
        var info = statfs()
        if statfs(url.path, &info) == 0 {
            total = Int64(info.f_blocks) * Int64(info.f_bsize)
            free = Int64(info.f_bavail) * Int64(info.f_bsize)
        }
        return Drive(name: volumeName, url: url, connection: connection,
                     totalBytes: total, freeBytes: free, isSolidState: found.solidState)
    }

    /// Đi ngược cây IORegistry từ phân vùng lên tới thiết bị cắm vào máy (USB, Thunderbolt, PCIe…).
    private static func walk(from media: io_service_t)
        -> (connection: Connection, external: Bool, solidState: Bool, diskImage: Bool) {
        var connection: Connection = .unknown
        var external = false
        var solidState = false
        var diskImage = false
        var thunderbolt = false
        var link: (generation: Int, lanes: Int)?

        var current = media
        IOObjectRetain(current)
        for _ in 0..<48 {
            let className = Self.className(of: current)
            if className.contains("HDIX") || className.contains("DiskImage") {
                diskImage = true
            }
            if let characteristics = property(current, "Device Characteristics") as? [String: Any],
               (characteristics["Medium Type"] as? String) == "Solid State" {
                solidState = true
            }
            if case .unknown = connection, let speed = property(current, "USBSpeed") as? NSNumber {
                connection = .usb(code: speed.intValue)
                external = true
            }
            if link == nil, let status = property(current, "IOPCIExpressLinkStatus") as? NSNumber {
                // Thanh ghi Link Status của PCIe: 4 bit thấp là tốc độ (thế hệ), 6 bit tiếp theo là số làn.
                let value = status.intValue
                link = (value & 0xF, (value >> 4) & 0x3F)
            }
            if className.contains("Thunderbolt") || className.contains("USB4") {
                thunderbolt = true
                external = true
            }
            if className.contains("SDXC") {
                external = true
                if case .unknown = connection {
                    connection = .sdCard
                }
            }
            var parent: io_registry_entry_t = 0
            guard IORegistryEntryGetParentEntry(current, kIOServicePlane, &parent) == KERN_SUCCESS else { break }
            IOObjectRelease(current)
            current = parent
        }
        IOObjectRelease(current)

        if case .unknown = connection, thunderbolt {
            connection = .pcie(generation: link?.generation ?? 0, lanes: link?.lanes ?? 0, thunderbolt: true)
        }
        return (connection, external, solidState, diskImage)
    }

    private static func property(_ entry: io_registry_entry_t, _ key: String) -> Any? {
        IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }

    private static func className(of entry: io_registry_entry_t) -> String {
        (IOObjectCopyClass(entry)?.takeRetainedValue() as String?) ?? ""
    }
}
