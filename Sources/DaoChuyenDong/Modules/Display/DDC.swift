import CoreGraphics
import Foundation
import IOKit

/// DDC/CI trên máy chip Apple: nói chuyện thẳng với màn ngoài qua cáp (USB-C/DisplayPort)
/// để chỉnh đèn nền thật của màn, giống MonitorControl và BetterDisplay.
/// Dùng hàm riêng IOAVService… của macOS, tìm lúc chạy. Mọi lệnh đều chậm (chục ms) nên chỉ chạy
/// ngoài luồng chính.
enum DDC {
    private typealias CreateFunction = @convention(c) (CFAllocator?, io_service_t) -> Unmanaged<CFTypeRef>?
    private typealias I2CFunction = @convention(c) (CFTypeRef, UInt32, UInt32, UnsafeMutableRawPointer, UInt32) -> IOReturn

    private static let ioKitPath = "/System/Library/Frameworks/IOKit.framework/IOKit"
    private static let create: CreateFunction? = DynamicSymbol.load(["IOAVServiceCreateWithService"], libraries: [ioKitPath])
    private static let readI2C: I2CFunction? = DynamicSymbol.load(["IOAVServiceReadI2C"], libraries: [ioKitPath])
    private static let writeI2C: I2CFunction? = DynamicSymbol.load(["IOAVServiceWriteI2C"], libraries: [ioKitPath])

    /// Mã VCP của độ sáng.
    static let brightness: UInt8 = 0x10

    /// Các cổng màn ngoài có thể nói DDC.
    static func externalServices() -> [CFTypeRef] {
        guard let create else { return [] }
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("DCPAVServiceProxy"), &iterator) == KERN_SUCCESS else {
            return []
        }
        defer { IOObjectRelease(iterator) }
        var result: [CFTypeRef] = []
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            let location = IORegistryEntryCreateCFProperty(service, "Location" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? String
            guard location == "External", let av = create(kCFAllocatorDefault, service)?.takeRetainedValue() else { continue }
            result.append(av)
        }
        return result
    }

    /// Các cổng màn ngoài có thể nói DDC, kèm thông tin EDID của màn cắm ở cổng đó (để ghép đúng màn khi cắm nhiều
    /// màn). Trong cây IORegistry, cổng DCPAVServiceProxy nằm sau khung màn (AppleCLCD2 / IOMobileFramebufferShim)
    /// của nó, nên đi theo thứ tự cây và gán cho mỗi cổng thông tin của khung màn gặp ngay trước đó, như MonitorControl.
    static func externalPorts() -> [DDCPort] {
        guard let create else { return [] }
        let root = IORegistryGetRootEntry(kIOMainPortDefault)
        defer { IOObjectRelease(root) }
        var iterator: io_iterator_t = 0
        guard IORegistryEntryCreateIterator(root, kIOServicePlane, IOOptionBits(kIORegistryIterateRecursively),
                                            &iterator) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iterator) }
        var info = DDCPort.Info()
        var result: [DDCPort] = []
        while case let entry = IOIteratorNext(iterator), entry != 0 {
            defer { IOObjectRelease(entry) }
            if IOObjectConformsTo(entry, "AppleCLCD2") != 0 || IOObjectConformsTo(entry, "IOMobileFramebufferShim") != 0 {
                info = DDCPort.Info(entry: entry)
            } else if IOObjectConformsTo(entry, "DCPAVServiceProxy") != 0 {
                let location = IORegistryEntryCreateCFProperty(entry, "Location" as CFString, kCFAllocatorDefault, 0)?
                    .takeRetainedValue() as? String
                guard location == "External", let av = create(kCFAllocatorDefault, entry)?.takeRetainedValue() else { continue }
                result.append(DDCPort(service: av, info: info, order: result.count))
            }
        }
        return result
    }

    static func write(_ service: CFTypeRef, vcp: UInt8, value: UInt16) -> Bool {
        communicate(service, send: [vcp, UInt8(value >> 8), UInt8(value & 0xFF)], replyCount: 0) != nil
    }

    static func read(_ service: CFTypeRef, vcp: UInt8) -> (current: UInt16, max: UInt16)? {
        guard let reply = communicate(service, send: [vcp], replyCount: 11) else { return nil }
        let maximum = UInt16(reply[6]) << 8 | UInt16(reply[7])
        let current = UInt16(reply[8]) << 8 | UInt16(reply[9])
        return (current, maximum)
    }

    /// Gói tin DDC theo cách MonitorControl đã kiểm chứng: độ dài, mã lệnh, dữ liệu, checksum; ghi 2 lần, thử lại 4 lần.
    private static func communicate(_ service: CFTypeRef, send: [UInt8], replyCount: Int) -> [UInt8]? {
        guard let writeI2C, let readI2C else { return nil }
        var packet: [UInt8] = [UInt8(0x80 | (send.count + 1)), UInt8(send.count)] + send + [0]
        var checksum: UInt8 = send.count == 1 ? 0x6E : 0x6E ^ 0x51
        for index in 0..<(packet.count - 1) {
            checksum ^= packet[index]
        }
        packet[packet.count - 1] = checksum

        for _ in 0..<4 {
            var wrote = false
            for _ in 0..<2 {
                usleep(10_000)
                if writeI2C(service, 0x37, 0x51, &packet, UInt32(packet.count)) == 0 {
                    wrote = true
                }
            }
            if replyCount == 0 {
                if wrote { return [] }
            } else {
                usleep(50_000)
                var reply = [UInt8](repeating: 0, count: replyCount)
                if readI2C(service, 0x37, 0x51, &reply, UInt32(reply.count)) == 0 {
                    var check: UInt8 = 0x50
                    for index in 0..<(reply.count - 1) {
                        check ^= reply[index]
                    }
                    if check == reply[reply.count - 1] {
                        return reply
                    }
                }
            }
            usleep(20_000)
        }
        return nil
    }
}

/// Gửi độ sáng xuống màn ngoài ở luồng riêng. Bấm phím liên tục thì chỉ gửi giá trị mới nhất,
/// không xếp hàng hàng chục lệnh chậm.
final class DDCWriter: @unchecked Sendable {
    let service: CFTypeRef
    private let queue = DispatchQueue(label: "local.daochuyendong.ddc")
    private let lock = NSLock()
    private var target: UInt16?
    private var running = false

    init(service: CFTypeRef) {
        self.service = service
    }

    func setBrightness(_ value: UInt16) {
        lock.lock()
        target = value
        let shouldStart = !running
        running = true
        lock.unlock()
        guard shouldStart else { return }
        queue.async { [self] in
            while true {
                lock.lock()
                guard let value = target else {
                    running = false
                    lock.unlock()
                    return
                }
                target = nil
                lock.unlock()
                _ = DDC.write(service, vcp: DDC.brightness, value: value)
            }
        }
    }
}

/// Một cổng DDC của màn ngoài và thông tin EDID của màn cắm vào đó.
struct DDCPort {
    struct Info {
        var edidUUID: String?
        var productName: String?
        var serial: Int?
        var manufacturer: String?
        var productID: Int?

        init() {}

        /// Đọc từ khung màn (AppleCLCD2 / IOMobileFramebufferShim).
        init(entry: io_registry_entry_t) {
            edidUUID = IORegistryEntryCreateCFProperty(entry, "EDID UUID" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? String
            let attributes = IORegistryEntryCreateCFProperty(entry, "DisplayAttributes" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? [String: Any]
            let product = attributes?["ProductAttributes"] as? [String: Any]
            productName = product?["ProductName"] as? String
            serial = (product?["SerialNumber"] as? NSNumber)?.intValue
            manufacturer = product?["ManufacturerID"] as? String
            productID = (product?["ProductID"] as? NSNumber)?.intValue
        }
    }

    let service: CFTypeRef
    let info: Info
    /// Thứ tự trong cây IORegistry (dùng khi hai màn giống hệt nhau, không phân biệt được).
    let order: Int
}

/// Ghép cổng DDC với đúng màn ngoài khi cắm nhiều màn: so hãng, mã sản phẩm, số serial, tên trong EDID với
/// thông tin macOS báo cho từng màn. Chỉ một màn ngoài thì lấy cổng đầu tiên trả lời được, như trước.
enum DDCMatch {
    /// Thông tin một màn ngoài theo macOS (đọc ở luồng chính rồi mới chuyển sang luồng nền).
    struct Display: Sendable {
        let id: CGDirectDisplayID
        let vendor: UInt32
        let model: UInt32
        let serial: UInt32
        let name: String

        @MainActor init(id: CGDirectDisplayID) {
            self.id = id
            vendor = CGDisplayVendorNumber(id)
            model = CGDisplayModelNumber(id)
            serial = CGDisplaySerialNumber(id)
            name = DisplayList.name(for: id)
        }
    }

    /// Cổng đã ghép và độ sáng đọc được lúc thử.
    struct Reading: @unchecked Sendable {
        let service: CFTypeRef
        let current: UInt16
        let max: UInt16
    }

    /// Chậm (mỗi lần đọc DDC mất chục ms): chỉ gọi ngoài luồng chính.
    static func match(_ displays: [Display]) -> [CGDirectDisplayID: Reading] {
        // Chỉ giữ cổng trả lời được độ sáng (cổng trống, màn không hỗ trợ DDC thì bỏ).
        var ports: [(port: DDCPort, reading: Reading)] = []
        for port in DDC.externalPorts() {
            if let value = DDC.read(port.service, vcp: DDC.brightness), value.max > 0 {
                ports.append((port, Reading(service: port.service, current: value.current, max: value.max)))
            }
        }
        var result: [CGDirectDisplayID: Reading] = [:]
        var taken = Set<Int>()
        for display in displays {
            // Điểm bằng nhau thì max(by:) giữ cổng đứng trước trong cây.
            let best = ports
                .filter { !taken.contains($0.port.order) }
                .max { score($0.port.info, display) < score($1.port.info, display) }
            guard let best else { break }
            taken.insert(best.port.order)
            result[display.id] = best.reading
        }
        return result
    }

    private static func score(_ info: DDCPort.Info, _ display: Display) -> Int {
        var score = 0
        if let serial = info.serial, serial != 0, UInt32(truncatingIfNeeded: serial) == display.serial {
            score += 3
        }
        if let name = info.productName, !name.isEmpty, name == display.name {
            score += 2
        }
        if let productID = info.productID, UInt32(truncatingIfNeeded: productID) == display.model {
            score += 1
        }
        if let manufacturer = info.manufacturer, let vendor = eisa(manufacturer), vendor == display.vendor {
            score += 1
        }
        if let uuid = info.edidUUID?.uppercased(), uuid.count >= 8 {
            // EDID UUID bắt đầu bằng mã hãng (4 số hex) rồi mã sản phẩm (2 byte, byte thấp trước).
            if uuid.hasPrefix(String(format: "%04X", display.vendor)) {
                score += 1
            }
            let product = String(format: "%02X%02X", display.model & 0xFF, (display.model >> 8) & 0xFF)
            if uuid.dropFirst(4).hasPrefix(product) {
                score += 1
            }
        }
        return score
    }

    /// Mã hãng 3 chữ cái trong EDID (DEL, SAM…) đổi ra số như CGDisplayVendorNumber trả về.
    private static func eisa(_ code: String) -> UInt32? {
        let letters = Array(code.uppercased().utf8)
        guard letters.count == 3, letters.allSatisfy({ $0 >= 65 && $0 <= 90 }) else { return nil }
        return letters.reduce(UInt32(0)) { ($0 << 5) | UInt32($1 - 64) }
    }
}
