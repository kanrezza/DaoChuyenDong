import AppKit
import CoreGraphics

/// Bắt các phím âm lượng và độ sáng (sự kiện "system defined" của macOS).
/// Chỉ đăng ký đúng loại sự kiện này: các phím gõ thường không đi qua Đảo Chuyển Động. Cần quyền Trợ năng.
final class MediaKeyTap {
    enum Key {
        case volumeUp, volumeDown, mute, brightnessUp, brightnessDown
    }

    /// (phím, đang nhấn xuống?, phím bổ trợ) → true nếu Đảo Chuyển Động đã xử lý (macOS không xử lý nữa).
    var handler: ((Key, Bool, NSEvent.ModifierFlags) -> Bool)?

    fileprivate var port: CFMachPort?
    private var source: CFRunLoopSource?

    var isRunning: Bool { port != nil }

    @discardableResult
    func start() -> Bool {
        if port != nil { return true }
        let mask = CGEventMask(1 << 14) // NX_SYSDEFINED
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap,
                                           place: .headInsertEventTap,
                                           options: .defaultTap,
                                           eventsOfInterest: mask,
                                           callback: mediaKeyCallback,
                                           userInfo: Unmanaged.passUnretained(self).toOpaque()) else {
            return false
        }
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        self.port = port
        self.source = source
        return true
    }

    /// Gỡ hẳn event tap: phím âm lượng / độ sáng trở về cho macOS xử lý.
    func stop() {
        guard let port else { return }
        CGEvent.tapEnable(tap: port, enable: false)
        if let source {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        CFMachPortInvalidate(port)
        self.port = nil
        self.source = nil
    }

    fileprivate func handle(_ event: CGEvent) -> Bool {
        guard let nsEvent = NSEvent(cgEvent: event), nsEvent.subtype.rawValue == 8 else { return false }
        let data = nsEvent.data1
        let code = (data & 0xFFFF_0000) >> 16
        let state = (data & 0x0000_FF00) >> 8
        let isDown = state == 0x0A
        let key: Key
        switch code {
        case 0: key = .volumeUp
        case 1: key = .volumeDown
        case 7: key = .mute
        case 2: key = .brightnessUp
        case 3: key = .brightnessDown
        default: return false
        }
        return handler?(key, isDown, nsEvent.modifierFlags) ?? false
    }
}

private func mediaKeyCallback(proxy: CGEventTapProxy,
                              type: CGEventType,
                              event: CGEvent,
                              userInfo: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    guard let userInfo else { return Unmanaged.passUnretained(event) }
    let tap = Unmanaged<MediaKeyTap>.fromOpaque(userInfo).takeUnretainedValue()
    // macOS tạm tắt event tap nếu xử lý chậm: bật lại ngay.
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        if let port = tap.port {
            CGEvent.tapEnable(tap: port, enable: true)
        }
        return Unmanaged.passUnretained(event)
    }
    guard type.rawValue == 14 else { return Unmanaged.passUnretained(event) }
    return tap.handle(event) ? nil : Unmanaged.passUnretained(event)
}
