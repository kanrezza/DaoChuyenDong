import AppKit

/// Báo khi app đang dùng chuyển sang/ra khỏi chế độ toàn màn hình.
/// Chỉ kiểm tra khi đổi Space hoặc đổi app, không kiểm tra định kỳ.
@MainActor
final class FullscreenWatcher: NSObject {
    var onChange: ((Bool) -> Void)?
    private(set) var isFullscreen = false
    private var checkTask: Task<Void, Never>?

    func start() {
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(self, selector: #selector(somethingChanged),
                           name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        center.addObserver(self, selector: #selector(somethingChanged),
                           name: NSWorkspace.didActivateApplicationNotification, object: nil)
        evaluate()
    }

    /// Island vừa chuyển sang màn khác: đo lại xem màn mới có app nào đang toàn màn hình không.
    func recheck() {
        somethingChanged()
    }

    @objc private func somethingChanged() {
        // Chờ macOS chuyển Space xong rồi mới đo.
        checkTask?.cancel()
        checkTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled else { return }
            self?.evaluate()
        }
    }

    private func evaluate() {
        let full = Self.frontmostAppIsFullscreen()
        guard full != isFullscreen else { return }
        isFullscreen = full
        onChange?(full)
    }

    /// App đang dùng có cửa sổ phủ kín đúng màn đang đặt Dynamic Island không.
    /// Có hai màn thì phải so cả vị trí: app toàn màn hình ở màn kia không được làm ẩn island ở màn này.
    /// Chỉ đọc khung cửa sổ (không đọc tên hay nội dung), nên không cần quyền Ghi màn hình.
    static func frontmostAppIsFullscreen() -> Bool {
        guard let app = NSWorkspace.shared.frontmostApplication,
              let target = NotchGeometry.targetScreen() else { return false }
        let pid = app.processIdentifier
        let screenSize = target.frame.size
        let screenOrigin = target.cgFrame.origin
        guard let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                       kCGNullWindowID) as? [[String: Any]] else { return false }
        for info in windows {
            guard let owner = info[kCGWindowOwnerPID as String] as? pid_t, owner == pid,
                  let layer = info[kCGWindowLayer as String] as? Int, layer == 0,
                  let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDict as CFDictionary) else { continue }
            if bounds.width >= screenSize.width - 1, bounds.height >= screenSize.height - 1,
               abs(bounds.minX - screenOrigin.x) < 2, abs(bounds.minY - screenOrigin.y) < 2 {
                return true
            }
        }
        return false
    }
}
