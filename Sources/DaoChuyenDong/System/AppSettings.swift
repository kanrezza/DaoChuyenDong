import Foundation

/// Cài đặt của Đảo Chuyển Động (lưu trong UserDefaults, ở ổ trong).
/// Tắt phần nào thì phần đó dừng hẳn: không còn event tap, phím tắt, tiến trình hay theo dõi file.
@MainActor
final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    /// Nhạc trên notch (trợ giúp perl + MediaRemote).
    @Published var musicEnabled: Bool { didSet { save(musicEnabled, Key.music) } }
    /// Bắt phím âm lượng / độ sáng để hiện HUD trên notch.
    @Published var mediaKeysEnabled: Bool { didSet { save(mediaKeysEnabled, Key.mediaKeys) } }
    /// ⌥Tab chuyển cửa sổ.
    @Published var switcherEnabled: Bool { didSet { save(switcherEnabled, Key.switcher) } }
    /// Cảnh báo từ Spotless (watch.jsonl).
    @Published var spotlessEnabled: Bool { didSet { save(spotlessEnabled, Key.spotless) } }
    /// Thông báo cắm sạc, pin yếu và tai nghe Bluetooth ở hai cánh notch.
    @Published var deviceAlertsEnabled: Bool { didSet { save(deviceAlertsEnabled, Key.devices) } }
    /// Thông báo file vừa tải xong trong ~/Downloads.
    @Published var downloadsEnabled: Bool { didSet { save(downloadsEnabled, Key.downloads) } }
    /// Đèn báo camera / micro đang dùng.
    @Published var privacyEnabled: Bool { didSet { save(privacyEnabled, Key.privacy) } }
    /// Ảnh vừa chụp màn hình + đang quay màn hình.
    @Published var captureEnabled: Bool { didSet { save(captureEnabled, Key.capture) } }
    /// Cắm / tháo ổ ngoài (SSD, USB, thẻ nhớ): tên, tốc độ kết nối, dung lượng.
    @Published var drivesEnabled: Bool { didSet { save(drivesEnabled, Key.drives) } }
    /// Có màn ngoài thì đặt Dynamic Island ở màn ngoài (cắm cáp tự chuyển sang, rút cáp về MacBook).
    @Published var preferExternalScreen: Bool { didSet { save(preferExternalScreen, Key.externalScreen) } }

    // Nhiều màn hình
    /// HUD âm lượng / độ sáng hiện ở màn đang có chuột (không chỉ ở màn có đảo).
    @Published var hudFollowsMouse: Bool { didSet { save(hudFollowsMouse, Key.hudFollowsMouse) } }
    /// Dynamic Island chuyển sang màn đang có chuột (bật thì không xét "Ưu tiên màn ngoài").
    @Published var islandFollowsMouse: Bool { didSet { save(islandFollowsMouse, Key.islandFollowsMouse) } }
    /// Phím độ sáng chỉ chỉnh màn đang có chuột; tắt thì chỉnh mọi màn cùng lúc.
    @Published var brightnessPerScreen: Bool { didSet { save(brightnessPerScreen, Key.brightnessPerScreen) } }
    /// Tab Điều khiển có độ sáng, độ phân giải cho từng màn ngoài; tắt thì chỉ màn ngoài đầu tiên.
    @Published var allExternalDisplays: Bool { didSet { save(allExternalDisplays, Key.allExternalDisplays) } }
    /// Bảng ⌥Tab chỉ hiện cửa sổ nằm ở màn đang có chuột.
    @Published var switcherThisScreen: Bool { didSet { save(switcherThisScreen, Key.switcherThisScreen) } }
    /// Trong bảng ⌥Tab, ⌥S đẩy cửa sổ đang chọn sang màn kế bên.
    @Published var switcherMoveKey: Bool { didSet { save(switcherMoveKey, Key.switcherMoveKey) } }
    /// Kích cỡ island: 1 = vừa; lớn hơn thì phóng to đều cả island (chữ vẫn nét).
    @Published var islandScale: Double {
        didSet {
            IslandScaleStore.shared.factor = CGFloat(islandScale)
            save(islandScale, Key.scale)
        }
    }

    /// Các cỡ cho chọn: (hệ số, tên).
    static let scaleChoices: [(value: Double, label: String)] = [(1.0, "Vừa"), (1.12, "Lớn"), (1.25, "Rất lớn")]
    /// Cỡ lớn nhất, để cửa sổ của island luôn đủ chỗ mà không phải đổi kích thước khi đổi cỡ.
    static let maxScale: Double = 1.25

    var scaleLabel: String {
        Self.scaleChoices.first(where: { abs($0.value - islandScale) < 0.001 })?.label ?? "Vừa"
    }
    /// Pomodoro: phút tập trung / nghỉ ngắn.
    @Published var focusMinutes: Int { didSet { save(focusMinutes, Key.focus) } }
    @Published var breakMinutes: Int { didSet { save(breakMinutes, Key.breakTime) } }

    static let focusChoices = [15, 25, 30, 45, 50]
    static let breakChoices = [5, 10, 15]

    private enum Key {
        static let music = "settings.music"
        static let mediaKeys = "settings.mediaKeys"
        static let switcher = "settings.switcher"
        static let spotless = "settings.spotless"
        static let devices = "settings.deviceAlerts"
        static let downloads = "settings.downloads"
        static let privacy = "settings.privacy"
        static let capture = "settings.capture"
        static let drives = "settings.drives"
        static let externalScreen = "settings.preferExternalScreen"
        static let hudFollowsMouse = "settings.hudFollowsMouse"
        static let islandFollowsMouse = "settings.islandFollowsMouse"
        static let brightnessPerScreen = "settings.brightnessPerScreen"
        static let allExternalDisplays = "settings.allExternalDisplays"
        static let switcherThisScreen = "settings.switcherThisScreen"
        static let switcherMoveKey = "settings.switcherMoveKey"
        static let scale = "settings.islandScale"
        static let focus = "settings.focusMinutes"
        static let breakTime = "settings.breakMinutes"
    }

    private init() {
        let defaults = UserDefaults.standard
        musicEnabled = defaults.object(forKey: Key.music) as? Bool ?? true
        mediaKeysEnabled = defaults.object(forKey: Key.mediaKeys) as? Bool ?? true
        switcherEnabled = defaults.object(forKey: Key.switcher) as? Bool ?? true
        spotlessEnabled = defaults.object(forKey: Key.spotless) as? Bool ?? true
        deviceAlertsEnabled = defaults.object(forKey: Key.devices) as? Bool ?? true
        downloadsEnabled = defaults.object(forKey: Key.downloads) as? Bool ?? true
        privacyEnabled = defaults.object(forKey: Key.privacy) as? Bool ?? true
        captureEnabled = defaults.object(forKey: Key.capture) as? Bool ?? true
        drivesEnabled = defaults.object(forKey: Key.drives) as? Bool ?? true
        preferExternalScreen = defaults.object(forKey: Key.externalScreen) as? Bool ?? true
        hudFollowsMouse = defaults.object(forKey: Key.hudFollowsMouse) as? Bool ?? true
        islandFollowsMouse = defaults.object(forKey: Key.islandFollowsMouse) as? Bool ?? false
        brightnessPerScreen = defaults.object(forKey: Key.brightnessPerScreen) as? Bool ?? true
        allExternalDisplays = defaults.object(forKey: Key.allExternalDisplays) as? Bool ?? true
        switcherThisScreen = defaults.object(forKey: Key.switcherThisScreen) as? Bool ?? false
        switcherMoveKey = defaults.object(forKey: Key.switcherMoveKey) as? Bool ?? true
        let savedScale = defaults.object(forKey: Key.scale) as? Double ?? 1
        let scale = min(max(savedScale, 1), Self.maxScale)
        islandScale = scale
        IslandScaleStore.shared.factor = CGFloat(scale)
        focusMinutes = defaults.object(forKey: Key.focus) as? Int ?? 25
        breakMinutes = defaults.object(forKey: Key.breakTime) as? Int ?? 5
    }

    private func save(_ value: Any, _ key: String) {
        UserDefaults.standard.set(value, forKey: key)
    }
}
