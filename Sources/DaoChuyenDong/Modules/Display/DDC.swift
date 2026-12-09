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
