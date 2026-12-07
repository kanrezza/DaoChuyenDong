import AppKit
import SwiftUI

/// Quản lý cửa sổ notch: kích thước theo trạng thái, đổi màn hình, ẩn khi toàn màn hình.
@MainActor
final class NotchWindowController: NSObject {
    private let model: NotchViewModel
    private let panel: NotchPanel
    private let container: NotchContainerView
    private let hosting: FirstMouseHostingView
    private let fullscreen = FullscreenWatcher()
    private var shrinkTask: Task<Void, Never>?

    init(screen: NSScreen) {
        let model = NotchViewModel(geometry: NotchGeometry(screen: screen))
        let frame = Self.frame(for: .closed, model: model)
        self.model = model
        self.panel = NotchPanel.make(frame: frame)
        self.container = NotchContainerView(frame: NSRect(origin: .zero, size: frame.size))
        self.hosting = FirstMouseHostingView(rootView: NotchView(model: model))
        super.init()

        container.model = model
        // Không để SwiftUI tự đổi kích thước cửa sổ; controller tự quyết.
        hosting.sizingOptions = []
        hosting.frame = container.bounds
        hosting.autoresizingMask = [.width, .height]
        container.addSubview(hosting)
        panel.contentView = container

        model.onStateChange = { [weak self] old, new in
            self?.stateWillChange(from: old, to: new)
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
    }

    // MARK: - Kích thước

    private static func frame(for state: NotchState, model: NotchViewModel) -> NSRect {
        let size = model.windowSize(for: state)
        let geo = model.geometry
        return NSRect(x: (geo.centerX - size.width / 2).rounded(),
                      y: geo.topY - size.height,
                      width: size.width.rounded(),
                      height: size.height)
    }

    /// Nở to: đổi khung cửa sổ ngay rồi mới chạy hiệu ứng.
    /// Thu nhỏ: chạy hiệu ứng xong mới thu khung, để không bị cắt hình giữa chừng.
    private func stateWillChange(from old: NotchState, to new: NotchState) {
        shrinkTask?.cancel()
        let target = Self.frame(for: new, model: model)
        let current = panel.frame
        if target.width >= current.width && target.height >= current.height {
            panel.setFrame(target, display: true)
        } else {
            shrinkTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 450_000_000)
                guard let self, !Task.isCancelled, self.model.state == new else { return }
                self.panel.setFrame(target, display: true)
            }
        }
    }

    // MARK: - Sự kiện hệ thống

    @objc private func screensChanged() {
        guard let screen = NotchGeometry.targetScreen() else { return }
        model.forceClose()
        model.geometry = NotchGeometry(screen: screen)
        panel.setFrame(Self.frame(for: .closed, model: model), display: true)
    }

    private func setHiddenForFullscreen(_ isFullscreen: Bool) {
        if isFullscreen {
            model.forceClose()
            panel.setFrame(Self.frame(for: .closed, model: model), display: false)
            panel.orderOut(nil)
        } else {
            panel.orderFrontRegardless()
        }
    }
}
