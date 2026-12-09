import AppKit
import ApplicationServices

/// Thứ tự dùng gần nhất của các cửa sổ, để ⌥Tab nhanh luôn quay về đúng cửa sổ vừa dùng trước đó.
///
/// Thứ tự trước–sau của WindowServer không đủ: nó chỉ xếp cửa sổ trên Space hiện tại, còn cửa sổ ở Space
/// toàn màn hình (Brave, YouTube toàn màn hình…) luôn bị xếp sau, nên từ Claude bấm ⌥Tab lại nhảy sang
/// một cửa sổ khác thay vì cửa sổ vừa dùng.
///
/// Theo dõi nhẹ, không hỏi vòng:
/// - đổi app hoặc đổi Space: ghi cửa sổ đang focus của app ở trước mặt;
/// - đổi cửa sổ trong cùng một app (⌘`, bấm sang cửa sổ khác): AXObserver gắn vào đúng một app đang ở trước mặt.
/// Chỉ giữ mã cửa sổ (con số), không đọc tên hay nội dung.
@MainActor
final class WindowRecency: NSObject {
    static let shared = WindowRecency()

    /// Mã cửa sổ, dùng gần nhất đứng đầu.
    private var order: [CGWindowID] = []
    private let limit = 100
    private var running = false
    private let myPID = ProcessInfo.processInfo.processIdentifier
    private var observer: AXObserver?
    private var observedApp: AXUIElement?
    private var observedPID: pid_t = 0

    func start() {
        guard !running else { return }
        running = true
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(self, selector: #selector(appActivated(_:)),
                           name: NSWorkspace.didActivateApplicationNotification, object: nil)
        center.addObserver(self, selector: #selector(spaceChanged),
                           name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        follow(NSWorkspace.shared.frontmostApplication)
    }

    func stop() {
        guard running else { return }
        running = false
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        detachObserver()
        order = []
    }

    /// Ghi ngay cửa sổ đang focus của app ở trước mặt (gọi lúc mở bảng ⌥Tab) và trả về mã của nó.
    /// nil: app đang dùng không có cửa sổ focus (ví dụ Finder chỉ đang ở màn hình nền).
    @discardableResult
    func noteFrontmost() -> CGWindowID? {
        guard let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != myPID else { return nil }
        return note(pid: app.processIdentifier)
    }

    /// 0 = vừa dùng. Cửa sổ chưa từng được focus từ lúc mở Đảo Chuyển Động thì không có trong bảng.
    func ranks() -> [CGWindowID: Int] {
        Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
    }

    // MARK: - Theo dõi

    @objc private func appActivated(_ notification: Notification) {
        follow(notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)
    }

    @objc private func spaceChanged() {
        // Vuốt sang app toàn màn hình: cửa sổ focus chỉ đổi sau khi macOS chuyển Space xong.
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 250_000_000)
            self?.noteFrontmost()
        }
    }

    private func follow(_ app: NSRunningApplication?) {
        guard running, let app, app.processIdentifier != myPID else { return }
        let pid = app.processIdentifier
        note(pid: pid)
        // App vừa được chuyển tới đôi khi chưa kịp đặt cửa sổ focus: ghi lại một lần nữa sau chút.
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 200_000_000)
            guard let self, NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return }
            self.note(pid: pid)
        }
        attachObserver(pid: pid)
    }

    @discardableResult
    private func note(pid: pid_t) -> CGWindowID? {
        let app = AXUIElementCreateApplication(pid)
        // App bị treo không được làm treo Đảo Chuyển Động.
        AXUIElementSetMessagingTimeout(app, 0.2)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXUIElementGetTypeID(),
              let id = axWindowID(value as! AXUIElement) else { return nil }
        bump(id)
        return id
    }

    fileprivate func noteWindow(_ element: AXUIElement) {
        guard let id = axWindowID(element) else { return }
        bump(id)
    }

    private func bump(_ id: CGWindowID) {
        guard order.first != id else { return }
        order.removeAll { $0 == id }
        order.insert(id, at: 0)
        if order.count > limit {
            order.removeLast(order.count - limit)
        }
    }

    // MARK: - Đổi cửa sổ trong cùng app

    /// Chỉ gắn vào app đang ở trước mặt; đổi app thì gỡ ra gắn sang app mới.
    private func attachObserver(pid: pid_t) {
        guard pid != observedPID else { return }
        detachObserver()
        var created: AXObserver?
        guard AXObserverCreate(pid, windowRecencyCallback, &created) == .success, let created else { return }
        let app = AXUIElementCreateApplication(pid)
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        guard AXObserverAddNotification(created, app, kAXFocusedWindowChangedNotification as CFString, refcon) == .success else {
            return
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(created), .defaultMode)
        observer = created
        observedApp = app
        observedPID = pid
    }

    private func detachObserver() {
        if let observer {
            if let observedApp {
                AXObserverRemoveNotification(observer, observedApp, kAXFocusedWindowChangedNotification as CFString)
            }
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
        }
        observer = nil
        observedApp = nil
        observedPID = 0
    }
}

/// macOS gọi trên luồng chính (nguồn sự kiện gắn vào run loop chính). `element` là cửa sổ vừa được focus.
private func windowRecencyCallback(_ observer: AXObserver, _ element: AXUIElement,
                                   _ notification: CFString, _ refcon: UnsafeMutableRawPointer?) {
    guard let refcon else { return }
    let recency = Unmanaged<WindowRecency>.fromOpaque(refcon).takeUnretainedValue()
    MainActor.assumeIsolated {
        recency.noteWindow(element)
    }
}
