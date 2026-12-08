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
    private let screenshots = NewFileWatcher.screenshots()
    private var monitors: [Any] = []
    private var mouseInside = false
    private var subscriptions = Set<AnyCancellable>()
    /// Màn island đang nằm (để biết khi nào thật sự chuyển màn).
    private var currentDisplayID: CGDirectDisplayID?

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
            NSLog("NotchFlow: đã bắt phím âm lượng / độ sáng")
        }
    }

    @objc private func accessibilityChanged() {
        // macOS cập nhật quyền chậm một chút sau thông báo.
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 800_000_000)
            self?.startMediaKeys()
        }
    }

    /// true: NotchFlow đã xử lý phím (macOS không hiện HUD của nó). false: để macOS xử lý như thường.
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
            model.showHUD(.volume(level: level, muted: muted))
            return true
        case .brightnessUp, .brightnessDown:
            let display = model.display
            guard display.canControlAny else { return false }
            guard isDown else { return true }
            display.adjustAll(by: key == .brightnessUp ? step : -step)
            model.showHUD(.brightness(builtIn: display.builtInBrightness,
                                      external: display.external?.ddcChecked == true ? display.external?.brightness : nil,
                                      externalName: display.external?.name))
            return true
        }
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
            NSLog("NotchFlow: island chuyển sang màn %@ (%@)",
                  screen.localizedName, screen.isBuiltIn ? "tích hợp" : "ngoài")
            // Màn mới có thể đang có app toàn màn hình (hoặc hết): đo lại để ẩn/hiện cho đúng.
            fullscreen.recheck()
        }
    }

    /// Toàn màn hình (xem YouTube, app toàn màn hình): island KHÔNG ẩn hẳn nữa, vì NotchFlow đã nhận phím âm lượng /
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
