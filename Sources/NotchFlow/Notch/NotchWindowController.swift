import AppKit
import SwiftUI

/// Quản lý cửa sổ notch.
/// Cửa sổ giữ kích thước cố định (đủ cho trạng thái lớn nhất) để hiệu ứng không bị giật;
/// ngoài vùng island thì cho click xuyên qua xuống menu bar và app bên dưới.
@MainActor
final class NotchWindowController: NSObject {
    private let model: NotchViewModel
    private let panel: NotchPanel
    private let hosting: FirstMouseHostingView
    private let fullscreen = FullscreenWatcher()
    private var monitors: [Any] = []
    private var mouseInside = false

    init(screen: NSScreen) {
        let model = NotchViewModel(geometry: NotchGeometry(screen: screen))
        let frame = Self.frame(for: model)
        self.model = model
        self.panel = NotchPanel.make(frame: frame)
        self.hosting = FirstMouseHostingView(rootView: NotchView(model: model,
                                                                 pomodoro: model.pomodoro,
                                                                 keepAwake: model.keepAwake))
        super.init()

        // Không để SwiftUI tự đổi kích thước cửa sổ.
        hosting.sizingOptions = []
        hosting.frame = NSRect(origin: .zero, size: frame.size)
        hosting.autoresizingMask = [.width, .height]
        panel.contentView = hosting
        panel.ignoresMouseEvents = true

        model.onStateChanged = { [weak self] _ in
            self?.updateMouse()
        }
        fullscreen.onChange = { [weak self] isFullscreen in
            self?.setHiddenForFullscreen(isFullscreen)
        }
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(screensChanged),
                                               name: NSApplication.didChangeScreenParametersNotification,
                                               object: nil)
    }

    func start() {
        panel.orderFrontRegardless()
        fullscreen.start()
        // Chỉ chạy khi chuột di chuyển (không hỏi vòng); việc xử lý chỉ là so một hình chữ nhật.
        let global = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] _ in
            self?.updateMouse()
        }
        let local = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] event in
            self?.updateMouse()
            return event
        }
        monitors = [global, local].compactMap { $0 }
    }

    private static func frame(for model: NotchViewModel) -> NSRect {
        let size = model.windowSize
        let geo = model.geometry
        return NSRect(x: (geo.centerX - size.width / 2).rounded(),
                      y: geo.topY - size.height,
                      width: size.width.rounded(),
                      height: size.height)
    }

    /// Chuột có nằm trong vùng island không: quyết định mở/thu,
    /// và chỉ nhận click khi chuột ở trên island (ngoài đó click xuyên qua).
    private func updateMouse() {
        guard panel.isVisible else { return }
        let inside = model.hotZone(for: model.state).contains(NSEvent.mouseLocation)
        if panel.ignoresMouseEvents == inside {
            panel.ignoresMouseEvents = !inside
        }
        guard inside != mouseInside else { return }
        mouseInside = inside
        if inside {
            model.mouseEntered()
        } else {
            model.mouseExited()
        }
    }

    // MARK: - Sự kiện hệ thống

    @objc private func screensChanged() {
        guard let screen = NotchGeometry.targetScreen() else { return }
        model.forceClose()
        model.geometry = NotchGeometry(screen: screen)
        panel.setFrame(Self.frame(for: model), display: true)
        mouseInside = false
        updateMouse()
    }

    private func setHiddenForFullscreen(_ isFullscreen: Bool) {
        if isFullscreen {
            model.forceClose()
            mouseInside = false
            panel.ignoresMouseEvents = true
            panel.orderOut(nil)
        } else {
            panel.orderFrontRegardless()
            updateMouse()
        }
    }
}
