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
    /// Có màn ngoài thì đặt Dynamic Island ở màn ngoài (cắm cáp tự chuyển sang, rút cáp về MacBook).
    @Published var preferExternalScreen: Bool { didSet { save(preferExternalScreen, Key.externalScreen) } }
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
        static let externalScreen = "settings.preferExternalScreen"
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
        preferExternalScreen = defaults.object(forKey: Key.externalScreen) as? Bool ?? true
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
