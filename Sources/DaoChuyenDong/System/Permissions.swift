import AppKit
import ApplicationServices

/// Quyền hệ thống Đảo Chuyển Động cần. Chỉ xin khi người dùng dùng tới tính năng cần quyền đó.
enum Permissions {
    /// Trợ năng (Accessibility): cần để đưa đúng một cửa sổ lên trước, đóng hay thu nhỏ cửa sổ.
    static var accessibility: Bool {
        AXIsProcessTrusted()
    }

    /// Hiện hộp thoại của macOS xin quyền Trợ năng (chỉ hiện khi chưa có quyền).
    @discardableResult
    static func requestAccessibility() -> Bool {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        return AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    /// Ghi màn hình: chỉ cần cho ảnh xem trước cửa sổ.
    static var screenRecording: Bool {
        CGPreflightScreenCaptureAccess()
    }

    @discardableResult
    static func requestScreenRecording() -> Bool {
        CGRequestScreenCaptureAccess()
    }
}
