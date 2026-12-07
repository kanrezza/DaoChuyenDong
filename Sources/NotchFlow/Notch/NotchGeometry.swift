import AppKit

/// Kích thước và vị trí notch, đo từ macOS lúc chạy (không ghi cứng con số).
struct NotchGeometry {
    /// Kích thước notch thật, đơn vị điểm. Màn không có notch thì là kích thước giả lập.
    let notchSize: CGSize
    /// Toạ độ x của tâm notch (toạ độ màn hình).
    let centerX: CGFloat
    /// Mép trên của màn hình (toạ độ màn hình, gốc ở góc dưới trái).
    let topY: CGFloat
    let hasNotch: Bool

    @MainActor
    init(screen: NSScreen) {
        topY = screen.frame.maxY
        if let rect = screen.notchRect {
            notchSize = rect.size
            centerX = rect.midX
            hasNotch = true
        } else {
            // Màn ngoài: giả lập một "notch" bằng chiều cao menu bar ở giữa mép trên.
            let menuBar = screen.frame.maxY - screen.visibleFrame.maxY
            notchSize = CGSize(width: 180, height: menuBar > 0 ? min(menuBar, 32) : 24)
            centerX = screen.frame.midX
            hasNotch = false
        }
    }

    /// Ưu tiên màn có notch (màn tích hợp của MacBook), không có thì lấy màn chính.
    @MainActor
    static func targetScreen() -> NSScreen? {
        NSScreen.screens.first(where: { $0.notchRect != nil }) ?? NSScreen.main ?? NSScreen.screens.first
    }
}

extension NSScreen {
    /// Vùng notch thật theo toạ độ màn hình; nil nếu màn này không có notch.
    /// Chiều cao lấy từ safeAreaInsets, chiều rộng là phần còn lại giữa hai vùng trống hai bên notch.
    var notchRect: CGRect? {
        let top = safeAreaInsets.top
        guard top > 0,
              let left = auxiliaryTopLeftArea,
              let right = auxiliaryTopRightArea else { return nil }
        let width = frame.width - left.width - right.width
        guard width > 0 else { return nil }
        return CGRect(x: frame.minX + left.width, y: frame.maxY - top, width: width, height: top)
    }
}
