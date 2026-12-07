import AppKit
import SwiftUI

/// Chứa giao diện SwiftUI. Bấm phát ăn ngay, không cần bấm lần đầu để "kích hoạt" cửa sổ.
final class FirstMouseHostingView: NSHostingView<NotchView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }
}

/// View gốc của cửa sổ notch: tự theo dõi chuột ra/vào vùng của mình.
/// Không dùng bộ theo dõi chuột toàn hệ thống, nên lúc notch thu gọn app gần như không tốn CPU.
final class NotchContainerView: NSView {
    weak var model: NotchViewModel?
    private var tracking: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking {
            removeTrackingArea(tracking)
        }
        let area = NSTrackingArea(rect: bounds,
                                  options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                  owner: self,
                                  userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) {
        model?.mouseEntered()
    }

    override func mouseExited(with event: NSEvent) {
        model?.mouseExited()
    }
}
