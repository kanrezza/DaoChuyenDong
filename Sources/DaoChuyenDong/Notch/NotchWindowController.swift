import AppKit
import Combine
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
    private let spotless = SpotlessWatcher()
    private let mediaKeys = MediaKeyTap()
    private let power = PowerWatcher()
    private let bluetooth = BluetoothWatcher()
    private let downloads = NewFileWatcher.downloads()
    private let drives = DriveWatcher()
    private let screenshots = NewFileWatcher.screenshots()
    private var monitors: [Any] = []
    private var mouseInside = false
    private var subscriptions = Set<AnyCancellable>()
    /// Màn island đang nằm (để biết khi nào thật sự chuyển màn).
    private var currentDisplayID: CGDirectDisplayID?
    /// HUD trên màn đang có chuột khi màn đó không có đảo (Cài đặt → Nhiều màn → HUD theo màn).
    private let screenHUD = ScreenHUDController()
    /// Đảo theo màn: màn chuột vừa sang, đợi chuột dừng ở đó một chút rồi mới dời đảo.
    private var followCandidate: CGDirectDisplayID?
    private var followTask: Task<Void, Never>?

    init(screen: NSScreen) {
        let model = NotchViewModel(geometry: NotchGeometry(screen: screen))
        let frame = Self.frame(for: model)
        self.model = model
        self.panel = NotchPanel.make(frame: frame)
        self.hosting = FirstMouseHostingView(rootView: NotchView(model: model,
                                                                 pomodoro: model.pomodoro,
                                                                 keepAwake: model.keepAwake,
                                                                 music: model.music,
                                                                 privacy: model.privacy,
                                                                 recording: model.recording))
        self.currentDisplayID = screen.displayID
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
            self?.fullscreenChanged(isFullscreen)
        }
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(screensChanged),
                                               name: NSApplication.didChangeScreenParametersNotification,
                                               object: nil)
    }

    /// Trả màu màn ngoài về như cũ nếu đang làm tối bằng phần mềm.
    func stop() {
        model.display.restoreSoftwareDimming()
        model.music.stop()
    }

    func start() {
        panel.orderFrontRegardless()
        fullscreen.start()
        // Chỉ chạy khi chuột di chuyển (không hỏi vòng); việc xử lý chỉ là so một hình chữ nhật.
        // Kéo file (leftMouseDragged) cũng phải mở được notch; nhả chuột (leftMouseUp) kết thúc kéo file ra khỏi kệ.
        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .leftMouseUp]
        let global = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] event in
            self?.handleMouse(event)
        }
        let local = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            self?.handleMouse(event)
            return event
        }
        monitors = [global, local].compactMap { $0 }

        // Cảnh báo từ Spotless Mac: chỉ thức dậy khi Spotless ghi dòng mới.
        spotless.onEvent = { [weak self] kind, text in
            self?.model.showSpotlessEvent(kind: kind, text: text)
        }
        // HUD: bắt phím âm lượng / độ sáng (cần quyền Trợ năng; chưa có thì đợi người dùng cấp).
        mediaKeys.handler = { [weak self] key, isDown, flags in
            self?.handleMediaKey(key, isDown: isDown, flags: flags) ?? false
        }
        DistributedNotificationCenter.default().addObserver(self,
                                                            selector: #selector(accessibilityChanged),
                                                            name: NSNotification.Name("com.apple.accessibility.api"),
                                                            object: nil)

        // Bật/tắt từng phần theo Cài đặt. Lần đăng ký đầu nhận giá trị hiện tại nên cũng là lúc khởi động.
        let settings = AppSettings.shared
        settings.$spotlessEnabled.removeDuplicates().sink { [weak self] enabled in
            if enabled { self?.spotless.start() } else { self?.spotless.stop() }
        }.store(in: &subscriptions)
        // Nhạc: trợ giúp MediaRemote chạy qua /usr/bin/perl, chỉ thức dậy khi đổi bài/trạng thái.
        settings.$musicEnabled.removeDuplicates().sink { [weak self] enabled in
            if enabled { self?.model.music.start() } else { self?.model.music.stop() }
        }.store(in: &subscriptions)
        settings.$mediaKeysEnabled.removeDuplicates().sink { [weak self] enabled in
            if enabled { self?.startMediaKeys(force: true) } else { self?.mediaKeys.stop() }
        }.store(in: &subscriptions)

        // Cắm sạc / tai nghe: hai cánh dài ra vài giây. Chỉ thức dậy khi macOS báo nguồn điện
        // hoặc Bluetooth đổi.
        power.onPluggedIn = { [weak self] reading in
            self?.model.showActivity(.charging(percent: reading.percent, isCharging: reading.charging))
        }
        power.onLowBattery = { [weak self] reading in
            self?.model.showLowBattery(percent: reading.percent)
        }
        bluetooth.onConnect = { [weak self] name, icon, battery in
            self?.model.showActivity(.headphones(name: name, icon: icon, battery: battery))
        }
        bluetooth.onBattery = { [weak self] name, battery in
            self?.model.updateHeadphoneBattery(name: name, battery: battery)
        }
        settings.$deviceAlertsEnabled.removeDuplicates().sink { [weak self] enabled in
            guard let self else { return }
            if enabled {
                self.power.start()
                self.bluetooth.start()
            } else {
                self.power.stop()
                self.bluetooth.stop()
            }
        }.store(in: &subscriptions)

        // Tải xong file: chỉ thức dậy khi thư mục Tải về có file thêm hoặc đổi tên.
        downloads.onFinished = { [weak self] url, others in
            self?.model.showDownloadFinished(url, others: others)
        }
        settings.$downloadsEnabled.removeDuplicates().sink { [weak self] enabled in
            if enabled { self?.downloads.start() } else { self?.downloads.stop() }
        }.store(in: &subscriptions)

        // Cắm / tháo ổ ngoài: chỉ thức dậy khi macOS báo có ổ được gắn hay tháo.
        drives.onMount = { [weak self] drive in
            self?.model.showDriveMounted(drive)
        }
        drives.onUnmount = { [weak self] name in
            self?.model.showDriveUnmounted(name)
        }
        drives.onChange = { [weak self] list in
            self?.model.updateDrives(list)
        }
        settings.$drivesEnabled.removeDuplicates().sink { [weak self] enabled in
            if enabled { self?.drives.start() } else { self?.drives.stop() }
        }.store(in: &subscriptions)

        // Đèn camera / micro: chỉ thức dậy khi thiết bị bắt đầu hay dừng chạy.
        model.privacy.onStarted = { [weak self] camera, app in
            self?.model.showPrivacyStarted(camera: camera, app: app)
        }
        settings.$privacyEnabled.removeDuplicates().sink { [weak self] enabled in
            if enabled { self?.model.privacy.start() } else { self?.model.privacy.stop() }
        }.store(in: &subscriptions)

        // Chụp / quay màn hình: ảnh vừa chụp hiện trên notch; đang quay thì chấm đỏ + thời gian.
        screenshots.onFinished = { [weak self] url, _ in
            self?.model.showScreenCapture(url)
        }
        settings.$captureEnabled.removeDuplicates().sink { [weak self] enabled in
            guard let self else { return }
            if enabled {
                self.screenshots.start()
                self.model.recording.start()
            } else {
                self.screenshots.stop()
                self.model.recording.stop()
            }
        }.store(in: &subscriptions)

        // Đổi "Ưu tiên màn ngoài" trong Cài đặt: chuyển island sang màn tương ứng ngay.
        // Publisher báo trước khi giá trị được gán, nên đợi một nhịp rồi mới đọc lại Cài đặt.
        settings.$preferExternalScreen.dropFirst().removeDuplicates().sink { [weak self] _ in
            Task { @MainActor in
                self?.screensChanged()
            }
        }.store(in: &subscriptions)

        // Bật/tắt "Đảo theo màn": bật thì theo màn đang có chuột, tắt thì về màn theo "Ưu tiên màn ngoài".
        // Chỉ dời khi đổi màn thật, để trang Cài đặt đang mở không bị đóng lại ngay lúc bấm.
        settings.$islandFollowsMouse.dropFirst().removeDuplicates().sink { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                NotchGeometry.followedDisplayID = AppSettings.shared.islandFollowsMouse
                    ? NSScreen.withMouse?.displayID
                    : nil
                if NotchGeometry.targetScreen()?.displayID != self.currentDisplayID {
                    self.screensChanged()
                }
            }
        }.store(in: &subscriptions)

        // Bật/tắt "Mọi màn ngoài": đọc lại danh sách màn ngoài cho tab Điều khiển.
        settings.$allExternalDisplays.dropFirst().removeDuplicates().sink { [weak self] _ in
            Task { @MainActor in
                self?.model.display.refresh()
            }
        }.store(in: &subscriptions)

        // Đổi Kích cỡ: island tự co giãn (sc() + notch ảo tính theo cỡ). Ở đây chỉ cập nhật vùng rê chuột,
        // đợi một nhịp vì publisher báo trước khi giá trị được gán.
        settings.$islandScale.dropFirst().removeDuplicates().sink { [weak self] _ in
            Task { @MainActor in
                self?.updateMouse()
            }
        }.store(in: &subscriptions)
    }

    // MARK: - Phím âm lượng / độ sáng

    /// `force`: gọi từ Cài đặt, lúc giá trị @Published chưa kịp đổi (publisher báo trước khi gán).
    private func startMediaKeys(force: Bool = false) {
        guard force || AppSettings.shared.mediaKeysEnabled else { return }
        guard Permissions.accessibility, !mediaKeys.isRunning else { return }
        if mediaKeys.start() {
            NSLog("đã bắt phím âm lượng / độ sáng")
        }
    }

    @objc private func accessibilityChanged() {
        // macOS cập nhật quyền chậm một chút sau thông báo.
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 800_000_000)
            self?.startMediaKeys()
        }
    }

    /// true: Đảo Chuyển Động đã xử lý phím (macOS không hiện HUD của nó). false: để macOS xử lý như thường.
    private func handleMediaKey(_ key: MediaKeyTap.Key, isDown: Bool, flags: NSEvent.ModifierFlags) -> Bool {
        // ⇧⌥ + phím: bước nhỏ 1/64 như macOS.
        let fine = flags.contains(.shift) && flags.contains(.option)
        let step: Float = fine ? 1.0 / 64 : 1.0 / 16
        switch key {
        case .volumeUp, .volumeDown, .mute:
            guard AudioVolume.isAdjustable else { return false }
            guard isDown else { return true }
            var muted = AudioVolume.isMuted()
            var level = AudioVolume.volume()
            switch key {
            case .mute:
                muted.toggle()
                AudioVolume.setMuted(muted)
            case .volumeUp:
                if muted {
                    muted = false
                    AudioVolume.setMuted(false)
                }
                level = min(1, level + step)
                AudioVolume.setVolume(level)
            default:
                level = max(0, level - step)
                AudioVolume.setVolume(level)
            }
            model.sound.update(level: level, muted: muted)
            showHUD(.volume(level: level, muted: muted))
            return true
        case .brightnessUp, .brightnessDown:
            let display = model.display
            guard display.canControlAny else { return false }
            let delta = key == .brightnessUp ? step : -step
            if AppSettings.shared.brightnessPerScreen, NSScreen.screens.count > 1,
               let screen = NSScreen.withMouse, let id = screen.displayID {
                // Độ sáng từng màn: chỉ chỉnh màn đang có chuột. Màn đó chưa chỉnh được (đang thử DDC…) thì để
                // macOS tự xử lý phím như thường.
                guard display.canControl(id) else { return false }
                guard isDown, let value = display.adjust(id, by: delta) else { return true }
                let builtIn = CGDisplayIsBuiltin(id) != 0
                showHUD(.brightness(builtIn: builtIn ? value : nil,
                                    external: builtIn ? nil : value,
                                    externalName: builtIn ? nil : screen.localizedName))
                return true
            }
            guard isDown else { return true }
            display.adjustAll(by: delta)
            showHUD(.brightness(builtIn: display.builtInBrightness,
                                external: display.external?.ddcChecked == true ? display.external?.brightness : nil,
                                externalName: display.external?.name))
            return true
        }
    }

    /// HUD hiện ở đảo, hoặc ở màn đang có chuột nếu màn đó không có đảo và đang bật "HUD theo màn".
    private func showHUD(_ info: HUDInfo) {
        if AppSettings.shared.hudFollowsMouse, NSScreen.screens.count > 1,
           let screen = NSScreen.withMouse, let id = screen.displayID, id != currentDisplayID {
            screenHUD.show(info, on: screen)
            return
        }
        screenHUD.hide()
        model.showHUD(info)
    }

    private static func frame(for model: NotchViewModel) -> NSRect {
        let size = model.windowSize
        let geo = model.geometry
        return NSRect(x: (geo.centerX - size.width / 2).rounded(),
                      y: geo.topY - size.height,
                      width: size.width.rounded(),
                      height: size.height)
    }

    private func handleMouse(_ event: NSEvent) {
        if event.type == .leftMouseUp {
            model.endDragOut()
        }
        updateMouse()
        followMouseScreen()
    }

    /// Đảo theo màn: chuột sang màn khác và dừng ở đó 0,4 giây thì dời đảo sang. Đảo đang mở, đang hiện HUD hay
    /// thông báo thì đợi nó thu gọn rồi mới dời (lần rê chuột sau). Chỉ so một hình chữ nhật mỗi lần chuột di chuyển.
    private func followMouseScreen() {
        guard AppSettings.shared.islandFollowsMouse, NSScreen.screens.count > 1,
              let id = NSScreen.withMouse?.displayID else { return }
        guard id != currentDisplayID else {
            followTask?.cancel()
            followCandidate = nil
            return
        }
        guard id != followCandidate else { return }
        followCandidate = id
        followTask?.cancel()
        followTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard let self, !Task.isCancelled else { return }
            self.followCandidate = nil
            guard self.model.state == .closed, self.model.activity == nil,
                  NSScreen.withMouse?.displayID == id else { return }
            NotchGeometry.followedDisplayID = id
            self.screensChanged()
        }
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

    /// Cắm/rút màn, đổi độ phân giải, đổi tuỳ chọn màn: đặt lại island lên đúng màn, đúng chỗ.
    @objc private func screensChanged() {
        guard let screen = NotchGeometry.targetScreen() else { return }
        let moved = screen.displayID != currentDisplayID
        currentDisplayID = screen.displayID
        model.forceClose()
        model.geometry = NotchGeometry(screen: screen)
        model.display.refresh()
        panel.setFrame(Self.frame(for: model), display: true)
        mouseInside = false
        updateMouse()
        if moved {
            NSLog("island chuyển sang màn %@ (%@)",
                  screen.localizedName, screen.isBuiltIn ? "tích hợp" : "ngoài")
            // Màn mới có thể đang có app toàn màn hình (hoặc hết): đo lại để ẩn/hiện cho đúng.
            fullscreen.recheck()
        }
    }

    /// Toàn màn hình (xem YouTube, app toàn màn hình): island KHÔNG ẩn hẳn nữa, vì Đảo Chuyển Động đã nhận phím âm lượng /
    /// độ sáng nên ẩn đi thì bấm phím không thấy gì.
    /// - MacBook có notch: giữ nguyên island (macOS để dải đen quanh notch khi toàn màn hình, island nằm trên đó).
    /// - Màn ngoài (notch ảo): lúc thu gọn thì ẩn và rê chuột không mở, để không che video; HUD, báo pin, tải xong… vẫn hiện.
    private func fullscreenChanged(_ isFullscreen: Bool) {
        if isFullscreen && !model.geometry.hasNotch {
            model.forceClose()
        }
        model.setFullscreen(isFullscreen)
        panel.orderFrontRegardless()
        updateMouse()
    }
}
