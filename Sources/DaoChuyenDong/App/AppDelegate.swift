import AppKit
import Combine

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var notch: NotchWindowController?
    private let switcher = SwitcherController()
    private var subscriptions = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard let screen = NotchGeometry.targetScreen() else {
            NSLog("không tìm thấy màn hình nào.")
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
        // Mở cùng macOS không tự bật: người dùng tự chọn trong Cài đặt của app (hoặc chuột phải vào notch).
        if !LaunchAtLogin.isInstalled {
            NSLog("đang chạy từ %@ (không phải /Applications). Dùng scripts/dev.sh run để cài vào ổ trong.",
                  Bundle.main.bundlePath)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        notch?.stop()
    }
}
