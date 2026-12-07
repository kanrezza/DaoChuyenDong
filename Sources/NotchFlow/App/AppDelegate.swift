import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var notch: NotchWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard let screen = NotchGeometry.targetScreen() else {
            NSLog("NotchFlow: không tìm thấy màn hình nào.")
            NSApp.terminate(nil)
            return
        }
        let controller = NotchWindowController(screen: screen)
        notch = controller
        controller.start()
    }
}
