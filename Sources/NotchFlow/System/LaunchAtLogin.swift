import Foundation
import ServiceManagement

/// Mở NotchFlow cùng macOS (hiện trong Cài đặt → Cài đặt chung → Mục đăng nhập).
@MainActor
enum LaunchAtLogin {
    static var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    /// App đang chạy từ ổ trong. Chạy từ ổ rời (BIWIN) thì không đăng ký mở cùng máy,
    /// vì rút ổ ra là mục đăng nhập trỏ vào chỗ không còn.
    static var isInstalled: Bool {
        Bundle.main.bundlePath.hasPrefix("/Applications/")
    }

    static func set(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            NSLog("NotchFlow: không đổi được tuỳ chọn mở cùng macOS: %@", error.localizedDescription)
        }
    }

    /// Lần đầu chạy từ /Applications thì bật mở cùng macOS một lần; sau đó theo lựa chọn của bạn
    /// (chuột phải vào notch → Mở cùng macOS).
    static func configureOnFirstInstall() {
        let key = "launchAtLoginConfigured"
        guard isInstalled, !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        if !isEnabled {
            set(true)
        }
    }
}
