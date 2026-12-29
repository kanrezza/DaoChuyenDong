import AppKit
import Carbon.HIToolbox
import SwiftUI

final class SwitcherHostingView: NSHostingView<SwitcherView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }
}

/// Bảng chuyển cửa sổ: giữ ⌥ rồi bấm Tab.
/// - Không cướp focus của app đang dùng: các phím trong lúc mở bảng là phím tắt tạm thời,
///   đăng ký khi mở và huỷ ngay khi đóng.
/// - Phát hiện nhả ⌥ bằng cách đọc trạng thái phím bổ trợ, chỉ trong lúc bảng đang mở.
@MainActor
final class SwitcherController: NSObject {
    private let hotKeys = HotKeyCenter()
    private let model = SwitcherModel()
    private let thumbnailer = WindowThumbnailer()
    /// Nuốt các phím bảng không dùng trong lúc bảng mở, để chúng không gõ vào app bên dưới.
    private let keyGuard = SwitcherKeyGuard()
    private var panel: NSPanel?
    private var sessionKeys: [UInt32] = []
    /// ⌥Tab và ⇧⌥Tab (đăng ký suốt lúc bật).
    private var mainKeys: [UInt32] = []
    private var modifierWatch: Task<Void, Never>?
    private var captureTask: Task<Void, Never>?
    private var isOpen = false

    private static let askedScreenRecordingKey = "askedScreenRecording"

    func start() {
        guard mainKeys.isEmpty else { return }
        WindowRecency.shared.start()
        // Khoá máy hay màn hình ngủ: bỏ ảnh xem trước các cửa sổ khỏi bộ nhớ.
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(purgeThumbnails),
                                                          name: NSWorkspace.screensDidSleepNotification, object: nil)
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(purgeThumbnails),
                                                            name: NSNotification.Name("com.apple.screenIsLocked"),
                                                            object: nil)
        model.onPick = { [weak self] index in
            self?.commit(index: index)
        }
        model.onClose = { [weak self] index in
            self?.closeWindow(at: index)
        }
        model.onQuit = { [weak self] index in
            self?.quitApp(at: index)
        }
        let forward = hotKeys.register(keyCode: kVK_Tab, modifiers: optionKey) { [weak self] in
            self?.tabPressed(forward: true)
        }
        let backward = hotKeys.register(keyCode: kVK_Tab, modifiers: optionKey | shiftKey) { [weak self] in
            self?.tabPressed(forward: false)
        }
        mainKeys = [forward, backward].compactMap { $0 }
    }

    /// Tắt trong Cài đặt: trả ⌥Tab lại cho macOS / app khác.
    func stop() {
        if isOpen {
            cancel()
        }
        for id in mainKeys {
            hotKeys.unregister(id)
        }
        mainKeys = []
        WindowRecency.shared.stop()
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        DistributedNotificationCenter.default().removeObserver(self)
        thumbnailer.clear()
    }

    @objc private func purgeThumbnails() {
        thumbnailer.clear()
    }

    // MARK: - Mở / chuyển / đóng

    private func tabPressed(forward: Bool) {
        if isOpen {
            move(by: forward ? 1 : -1)
        } else {
            open(forward: forward)
        }
    }

    private func open(forward: Bool) {
        guard Permissions.accessibility else {
            // Lần đầu: macOS hiện hộp thoại dẫn tới Cài đặt → Quyền riêng tư → Trợ năng.
            Permissions.requestAccessibility()
            return
        }
        // Cửa sổ đang dùng tính là "vừa dùng", để danh sách xếp đúng thứ tự dùng gần nhất.
        let current = WindowRecency.shared.noteFrontmost()
        let settings = AppSettings.shared
        let multiScreen = NSScreen.screens.count > 1
        // ⌥Tab màn này: chỉ cửa sổ ở màn đang có chuột (cũng là màn hiện bảng).
        let screen = settings.switcherThisScreen && multiScreen ? NSScreen.withMouse : nil
        let items = WindowCatalog.currentWindows(onlyOn: screen)
        guard !items.isEmpty else { return }
        model.canMoveScreens = settings.switcherMoveKey && multiScreen

        if !Permissions.screenRecording && !UserDefaults.standard.bool(forKey: Self.askedScreenRecordingKey) {
            UserDefaults.standard.set(true, forKey: Self.askedScreenRecordingKey)
            Permissions.requestScreenRecording()
        }

        model.items = items
        // Ô đầu là cửa sổ đang dùng thì bắt đầu ở ô thứ hai (cửa sổ dùng trước đó). App đang dùng không có cửa sổ
        // (Finder chỉ ở màn hình nền…) thì ô đầu đã là cửa sổ cần về, bắt đầu ở đó.
        let startsWithCurrent: Bool
        if let current {
            startsWithCurrent = items.first?.id == current
        } else {
            // Không đọc được cửa sổ focus: đoán theo app đang dùng.
            startsWithCurrent = items.first.map {
                $0.pid == NSWorkspace.shared.frontmostApplication?.processIdentifier && !$0.onOtherSpace
            } ?? false
        }
        if items.count > 1 {
            model.selected = forward ? (startsWithCurrent ? 1 : 0) : items.count - 1
        } else {
            model.selected = 0
        }
        model.hasScreenRecording = Permissions.screenRecording
        model.thumbnails = thumbnailer.cachedImages(for: items.map(\.id))

        // Bấm ⌥Tab thật nhanh rồi nhả: chuyển ngay sang cửa sổ trước, không cần hiện bảng.
        guard optionIsDown() else {
            commit(index: model.selected)
            return
        }

        isOpen = true
        showPanel()
        registerSessionKeys()
        watchOptionRelease()
        captureThumbnails()
    }

    private func commit(index: Int) {
        let item = model.items.indices.contains(index) ? model.items[index] : nil
        close()
        if let item {
            WindowCatalog.focus(item)
        }
    }

    private func cancel() {
        close()
    }

    private func close() {
        isOpen = false
        keyGuard.stop()
        modifierWatch?.cancel()
        modifierWatch = nil
        captureTask?.cancel()
        captureTask = nil
        for id in sessionKeys {
            hotKeys.unregister(id)
        }
        sessionKeys = []
        panel?.orderOut(nil)
        // Giải phóng danh sách và ảnh đang hiện (bộ nhớ đệm nhỏ vẫn giữ trong thumbnailer).
        model.items = []
        model.thumbnails = [:]
    }

    // MARK: - Phím trong lúc mở bảng (người dùng vẫn đang giữ ⌥)

    private func registerSessionKeys() {
        let option = optionKey
        let columns = SwitcherLayout.columns(for: model.items.count)
        let bindings: [(Int, () -> Void)] = [
            (kVK_LeftArrow, { [weak self] in self?.move(by: -1) }),
            (kVK_RightArrow, { [weak self] in self?.move(by: 1) }),
            (kVK_UpArrow, { [weak self] in self?.move(by: -columns, wrap: false) }),
            (kVK_DownArrow, { [weak self] in self?.move(by: columns, wrap: false) }),
            (kVK_ANSI_W, { [weak self] in
                guard let self else { return }
                self.closeWindow(at: self.model.selected)
            }),
            (kVK_ANSI_M, { [weak self] in self?.minimizeSelectedWindow() }),
            (kVK_ANSI_Q, { [weak self] in
                guard let self else { return }
                self.quitApp(at: self.model.selected)
            }),
            // Luôn đăng ký S (kể cả khi chỉ có một màn), không thì ⌥S lọt xuống app bên dưới thành chữ "ß".
            (kVK_ANSI_S, { [weak self] in self?.moveSelectedToNextScreen() }),
            (kVK_Escape, { [weak self] in self?.cancel() }),
            (kVK_Return, { [weak self] in
                guard let self else { return }
                self.commit(index: self.model.selected)
            }),
        ]
        for (key, action) in bindings {
            if let id = hotKeys.register(keyCode: key, modifiers: option, handler: action) {
                sessionKeys.append(id)
            }
        }
        // Mọi phím khác bị nuốt cho tới khi đóng bảng. Tab (⌥Tab / ⇧⌥Tab) luôn được đi qua.
        keyGuard.start(allowing: bindings.map { $0.0 } + [kVK_Tab])
    }

    private func move(by delta: Int, wrap: Bool = true) {
        let count = model.items.count
        guard count > 0 else { return }
        var next = model.selected + delta
        if wrap {
            next = ((next % count) + count) % count
        } else {
            next = min(max(next, 0), count - 1)
        }
        model.selected = next
    }

    /// W hoặc nút Đóng trên ô: chỉ đóng cửa sổ đó (app vẫn chạy, vẫn hỏi lưu nếu cần).
    private func closeWindow(at index: Int) {
        guard model.items.indices.contains(index) else { return }
        let item = model.items[index]
        // Cửa sổ chỉ tìm thấy qua Dock hoặc ở Space khác thì không đóng thẳng được: báo bằng tiếng "bíp".
        guard WindowCatalog.canControl(item) else {
            NSSound.beep()
            return
        }
        WindowCatalog.close(item)
        removeItems { $0.id == item.id }
    }

    private func minimizeSelectedWindow() {
        guard model.items.indices.contains(model.selected) else { return }
        guard WindowCatalog.canControl(model.items[model.selected]) else {
            NSSound.beep()
            return
        }
        WindowCatalog.minimize(model.items[model.selected])
        model.items[model.selected].isMinimized = true
    }

    /// ⌥S: đẩy cửa sổ đang chọn sang màn kế bên. Bảng vẫn mở; nhả ⌥ là chuyển tới cửa sổ đó ở màn mới.
    /// Đang tắt trong Cài đặt, chỉ có một màn hay cửa sổ không đẩy được thì kêu "bíp".
    private func moveSelectedToNextScreen() {
        guard model.canMoveScreens, model.items.indices.contains(model.selected),
              WindowCatalog.moveToNextScreen(model.items[model.selected]) else {
            NSSound.beep()
            return
        }
    }

    /// Q hoặc nút Thoát trên ô: thoát hẳn app của cửa sổ đó (app vẫn hỏi lưu nếu cần).
    private func quitApp(at index: Int) {
        guard model.items.indices.contains(index) else { return }
        let item = model.items[index]
        // Finder không thoát theo cách thường: báo "bíp" thay vì gỡ khỏi bảng mà Finder vẫn chạy.
        guard NSRunningApplication(processIdentifier: item.pid)?.bundleIdentifier != "com.apple.finder" else {
            NSSound.beep()
            return
        }
        WindowCatalog.quitApp(of: item)
        removeItems { $0.pid == item.pid }
    }

    /// Gỡ ô khỏi bảng. Ô đang chọn vẫn được chọn tiếp (đóng một ô khác bằng chuột không làm nhảy lựa chọn).
    private func removeItems(where shouldRemove: (WindowItem) -> Bool) {
        let selectedID = model.items.indices.contains(model.selected) ? model.items[model.selected].id : nil
        model.items.removeAll(where: shouldRemove)
        if model.items.isEmpty {
            cancel()
            return
        }
        if let selectedID, let index = model.items.firstIndex(where: { $0.id == selectedID }) {
            model.selected = index
        } else {
            model.selected = min(model.selected, model.items.count - 1)
        }
        showPanel()
    }

    // MARK: - Nhả ⌥

    private func optionIsDown() -> Bool {
        CGEventSource.flagsState(.combinedSessionState).contains(.maskAlternate)
    }

    /// Chỉ chạy trong lúc bảng đang mở (thường vài giây), ~60 lần mỗi giây.
    private func watchOptionRelease() {
        modifierWatch?.cancel()
        modifierWatch = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 16_000_000)
                guard let self, self.isOpen else { return }
                if !self.optionIsDown() {
                    self.commit(index: self.model.selected)
                    return
                }
            }
        }
    }

    // MARK: - Ảnh xem trước

    private func captureThumbnails() {
        guard model.hasScreenRecording else { return }
        // Chụp cửa sổ đang chọn trước, rồi lần lượt các cửa sổ khác.
        var ordered = model.items.filter { !$0.isMinimized }.map(\.id)
        if model.items.indices.contains(model.selected) {
            let first = model.items[model.selected].id
            if let index = ordered.firstIndex(of: first) {
                ordered.remove(at: index)
                ordered.insert(first, at: 0)
            }
        }
        let size = CGSize(width: SwitcherLayout.cardWidth - 24, height: SwitcherLayout.thumbHeight - 8)
        captureTask = Task { @MainActor [weak self] in
            guard let thumbnailer = self?.thumbnailer else { return }
            let show: (CGWindowID, CGImage) -> Void = { [weak self] id, image in
                guard let self, self.isOpen else { return }
                self.model.thumbnails[id] = image
            }
            await thumbnailer.capture(ids: ordered, fitting: size, onImage: show)
            // Chụp bằng cách riêng: cửa sổ đã thu nhỏ chưa có ảnh (nội dung không đổi), và mọi cửa sổ ở Space khác
            // (thử lấy ảnh mới; hệ thống trả ảnh trống thì giữ ảnh đã chụp lần cuối lúc cửa sổ còn hiện).
            guard let self, self.isOpen else { return }
            let remaining = self.model.items
                .filter { ($0.isMinimized && self.model.thumbnails[$0.id] == nil) || $0.onOtherSpace }
                .map(\.id)
            await thumbnailer.captureMinimized(ids: remaining, fitting: size, onImage: show)
        }
    }

    // MARK: - Cửa sổ của bảng

    private func showPanel() {
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main else {
            return
        }
        let size = SwitcherLayout.panelSize(for: model.items.count)
        let frame = NSRect(x: (screen.frame.midX - size.width / 2).rounded(),
                           y: (screen.frame.midY - size.height / 2).rounded(),
                           width: size.width,
                           height: size.height)
        let panel = self.panel ?? makePanel()
        self.panel = panel
        panel.setFrame(frame, display: true)
        panel.orderFrontRegardless()
    }

    private func makePanel() -> NSPanel {
        let panel = NotchPanel(contentRect: .zero,
                               styleMask: [.borderless, .nonactivatingPanel],
                               backing: .buffered,
                               defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .transient]
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.animationBehavior = .none
        let hosting = SwitcherHostingView(rootView: SwitcherView(model: model))
        hosting.sizingOptions = []
        hosting.autoresizingMask = [.width, .height]
        panel.contentView = hosting
        return panel
    }
}
