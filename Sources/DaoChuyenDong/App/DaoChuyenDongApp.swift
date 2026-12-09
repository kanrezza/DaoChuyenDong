import AppKit

/// Điểm vào của app. Dùng AppKit trực tiếp (không dùng SwiftUI App) để tự quản lý cửa sổ notch.
@main
enum DaoChuyenDongMain {
    @MainActor
    static func main() {
        // Đổi tên từ NotchFlow: chép Cài đặt và kệ file cũ sang trước khi mọi phần khác đọc chúng.
        RenameMigration.run()
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        // Không hiện icon ở Dock, không chiếm menu bar.
        app.setActivationPolicy(.accessory)
        app.run()
    }
}
