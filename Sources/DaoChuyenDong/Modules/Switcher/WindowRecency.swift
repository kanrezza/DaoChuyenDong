import AppKit
import ApplicationServices

/// Thứ tự dùng gần nhất của các cửa sổ, để ⌥Tab nhanh luôn quay về đúng cửa sổ vừa dùng trước đó.
///
/// Thứ tự trước–sau của WindowServer không đủ: nó chỉ xếp cửa sổ trên Space hiện tại, còn cửa sổ ở Space
/// toàn màn hình (Brave, YouTube toàn màn hình…) luôn bị xếp sau, nên từ Claude bấm ⌥Tab lại nhảy sang
/// một cửa sổ khác thay vì cửa sổ vừa dùng.
///
/// Theo dõi nhẹ, không hỏi vòng:
/// - đổi app hoặc đổi Space: đợi macOS đổi xong rồi ghi cửa sổ đang focus của app ở trước mặt;
/// - đổi cửa sổ trong cùng một app (⌘`, bấm sang cửa sổ khác): AXObserver gắn vào đúng một app đang ở trước mặt;
/// - chuyển bằng ⌥Tab: ghi ngay cửa sổ được chọn, và trong lúc đang chuyển thì bỏ qua cửa sổ khác của cùng app.
/// Chỉ giữ mã cửa sổ (con số), không đọc tên hay nội dung. Thứ tự được lưu lại trên máy để mở lại Đảo Chuyển Động
/// không bị mất; khởi động lại máy thì bỏ (mã cửa sổ được đánh lại từ đầu).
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
    /// Đang chuyển bằng ⌥Tab tới cửa sổ này (hết hạn sau vài giây nếu không ai báo xong).
    private var pending: (pid: pid_t, id: CGWindowID, until: UInt64)?
    private var saveTask: Task<Void, Never>?
    private static let storeKey = "windowRecency.order"
    private static let bootKey = "windowRecency.boot"

    func start() {
        guard !running else { return }
        running = true
        load()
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
        pending = nil
        saveTask?.cancel()
        UserDefaults.standard.removeObject(forKey: Self.storeKey)
    }

    /// ⌥Tab bắt đầu chuyển tới cửa sổ này: tính là vừa dùng ngay, đúng ý người bấm.
    func beginSwitch(to id: CGWindowID, pid: pid_t) {
        bump(id)
        pending = (pid: pid, id: id, until: DispatchTime.now().uptimeNanoseconds + 4_000_000_000)
    }

    /// ⌥Tab chuyển xong. Không tới được thì ghi cửa sổ người dùng đang thật sự đứng.
    func endSwitch(reached: Bool) {
        let target = pending?.id
        pending = nil
        if reached, let target {
            bump(target)
        } else {
            noteFrontmost()
        }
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
        // Đợi một chút mới ghi: ngay lúc đổi app, macOS có thể chưa đổi cửa sổ focus (bấm vào một cửa sổ khác của
        // app đó), đọc ngay thì ra cửa sổ cũ và ghi nó lên trước cửa sổ vừa rời đi, ⌥Tab nhanh lại về nhầm chỗ.
        // Cửa sổ đổi trong lúc đợi thì AXObserver dưới đây đã ghi.
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 250_000_000)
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
        if !isStale(id, pid: pid) {
            bump(id)
        }
        return id
    }

    fileprivate func noteWindow(_ element: AXUIElement) {
        guard let id = axWindowID(element) else { return }
        var pid: pid_t = 0
        AXUIElementGetPid(element, &pid)
        guard !isStale(id, pid: pid) else { return }
        bump(id)
    }

    /// Đang ⌥Tab sang một cửa sổ của app này mà macOS báo cửa sổ khác của nó: đó là cửa sổ cũ, chưa kịp đổi.
    private func isStale(_ id: CGWindowID, pid: pid_t) -> Bool {
        guard let pending else { return false }
        guard DispatchTime.now().uptimeNanoseconds < pending.until else {
            self.pending = nil
            return false
        }
        return pid == pending.pid && id != pending.id
    }

    private func bump(_ id: CGWindowID) {
        guard order.first != id else { return }
        order.removeAll { $0 == id }
        order.insert(id, at: 0)
        if order.count > limit {
            order.removeLast(order.count - limit)
        }
        scheduleSave()
    }

    // MARK: - Lưu trên máy

    /// Gom lại ghi một lần sau 2 giây, không ghi đĩa mỗi lần đổi cửa sổ.
    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard let self, !Task.isCancelled, self.running else { return }
            UserDefaults.standard.set(self.order.map { Int($0) }, forKey: Self.storeKey)
            UserDefaults.standard.set(Self.bootTime(), forKey: Self.bootKey)
        }
    }

    /// Lấy lại thứ tự đã lưu, chỉ giữ cửa sổ còn mở. Máy đã khởi động lại thì bỏ hết.
    private func load() {
        let defaults = UserDefaults.standard
        guard defaults.integer(forKey: Self.bootKey) == Self.bootTime(),
              let saved = defaults.array(forKey: Self.storeKey) as? [Int] else { return }
        var alive = Set<CGWindowID>()
        if let list = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] {
            for info in list {
                if let number = info[kCGWindowNumber as String] as? CGWindowID {
                    alive.insert(number)
                }
            }
        }
        order = saved.map { CGWindowID($0) }.filter { alive.contains($0) }
    }

    /// Thời điểm máy khởi động (giây). Mã cửa sổ chỉ có nghĩa trong một lần khởi động.
    private static func bootTime() -> Int {
        var boot = timeval()
        var size = MemoryLayout<timeval>.size
        var mib: [Int32] = [CTL_KERN, KERN_BOOTTIME]
        guard sysctl(&mib, 2, &boot, &size, nil, 0) == 0 else { return 0 }
        return Int(boot.tv_sec)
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
