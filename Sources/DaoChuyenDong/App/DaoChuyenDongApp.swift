import AppKit

/// Điểm vào của app. Dùng AppKit trực tiếp (không dùng SwiftUI App) để tự quản lý cửa sổ notch.
@main
enum DaoChuyenDongMain {
    @MainActor
    static func main() {
        // Tự kiểm tra (scripts/check.sh): đo rồi thoát, không mở giao diện.
        if SelfTest.isRequested {
            _ = NSApplication.shared
            exit(SelfTest.run())
        }
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        // Không hiện icon ở Dock, không chiếm menu bar.
        app.setActivationPolicy(.accessory)
        app.run()
    }
}
