import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var notch: NotchWindowController?
    private let switcher = SwitcherController()

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard let screen = NotchGeometry.targetScreen() else {
            NSLog("NotchFlow: không tìm thấy màn hình nào.")
            NSApp.terminate(nil)
            return
        }
        let controller = NotchWindowController(screen: screen)
        notch = controller
        controller.start()
        // Chuyển cửa sổ (⌥Tab) chạy độc lập với notch.
        switcher.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        notch?.stop()
    }
}
