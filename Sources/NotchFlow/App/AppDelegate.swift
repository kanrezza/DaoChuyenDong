import AppKit
import Combine

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var notch: NotchWindowController?
    private let switcher = SwitcherController()
    private var subscriptions = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard let screen = NotchGeometry.targetScreen() else {
            NSLog("NotchFlow: không tìm thấy màn hình nào.")
            NSApp.terminate(nil)
            return
        }
        let controller = NotchWindowController(screen: screen)
        notch = controller
        controller.start()
        // Chuyển cửa sổ (⌥Tab) chạy độc lập với notch; bật/tắt theo Cài đặt.
        AppSettings.shared.$switcherEnabled.removeDuplicates().sink { [weak self] enabled in
            if enabled { self?.switcher.start() } else { self?.switcher.stop() }
        }.store(in: &subscriptions)
        // Chạy từ /Applications: lần đầu tự bật mở cùng macOS, để rút ổ BIWIN vẫn dùng bình thường.
        LaunchAtLogin.configureOnFirstInstall()
        if !LaunchAtLogin.isInstalled {
            NSLog("NotchFlow: đang chạy từ %@ (không phải /Applications). Dùng scripts/dev.sh run để cài vào ổ trong.",
                  Bundle.main.bundlePath)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        notch?.stop()
    }
}
