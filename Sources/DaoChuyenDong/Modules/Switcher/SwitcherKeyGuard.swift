import AppKit
import CoreGraphics

/// Trong lúc bảng ⌥Tab đang mở: nuốt mọi phím gõ, trừ các phím bảng dùng (Tab, mũi tên, W, M, Q, S, Esc, Return).
/// Bảng không cướp focus của app đang dùng, nên thiếu lớp này thì ⌥ + một phím bảng không dùng (⌥S ra "ß", ⌥A ra "å"…)
/// sẽ gõ thẳng vào app bên dưới, ví dụ ô chat đang viết dở.
/// Chỉ bật trong lúc bảng mở (thường vài giây) và tắt ngay khi đóng. Chỉ nuốt lúc nhấn phím xuống; nhả phím luôn đi
/// qua để không app nào bị kẹt phím. Cần quyền Trợ năng (⌥Tab vốn đã cần).
final class SwitcherKeyGuard {
    fileprivate var port: CFMachPort?
    private var source: CFRunLoopSource?
    /// Mã phím được đi qua (để phím tắt của bảng vẫn chạy).
    fileprivate var allowed: Set<Int64> = []

    func start(allowing keyCodes: [Int]) {
        allowed = Set(keyCodes.map { Int64($0) })
        guard port == nil else { return }
        let mask = CGEventMask(1) << CGEventType.keyDown.rawValue
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap,
                                           place: .headInsertEventTap,
                                           options: .defaultTap,
                                           eventsOfInterest: mask,
                                           callback: switcherKeyGuardCallback,
                                           userInfo: Unmanaged.passUnretained(self).toOpaque()) else {
            NSLog("⌥Tab: không bật được lớp chặn phím (thiếu quyền Trợ năng?)")
            return
        }
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        self.port = port
        self.source = source
    }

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
}

private func switcherKeyGuardCallback(proxy: CGEventTapProxy,
                                      type: CGEventType,
                                      event: CGEvent,
                                      userInfo: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    guard let userInfo else { return Unmanaged.passUnretained(event) }
    let keyGuard = Unmanaged<SwitcherKeyGuard>.fromOpaque(userInfo).takeUnretainedValue()
    // macOS tạm tắt event tap nếu xử lý chậm: bật lại ngay.
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        if let port = keyGuard.port {
            CGEvent.tapEnable(tap: port, enable: true)
        }
        return Unmanaged.passUnretained(event)
    }
    guard type == .keyDown else { return Unmanaged.passUnretained(event) }
    let code = event.getIntegerValueField(.keyboardEventKeycode)
    return keyGuard.allowed.contains(code) ? Unmanaged.passUnretained(event) : nil
}
