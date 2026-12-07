import AppKit
import ApplicationServices

/// Hàm riêng của macOS (AltTab cũng dùng): lấy mã cửa sổ (CGWindowID) từ một phần tử Accessibility.
@_silgen_name("_AXUIElementGetWindow")
private func _AXUIElementGetWindow(_ element: AXUIElement, _ windowID: UnsafeMutablePointer<CGWindowID>) -> AXError

struct WindowItem: Identifiable {
    let id: CGWindowID
    let pid: pid_t
    let appName: String
    let title: String
    let icon: NSImage?
    var isMinimized: Bool
    let element: AXUIElement
    /// true khi `element` là ô của cửa sổ này trong Dock: một số app của Apple (Terminal, Cài đặt…)
    /// không khai cửa sổ đã thu nhỏ qua Accessibility, nên phải mở lại bằng cách "bấm" ô trong Dock.
    var viaDock = false
}

/// Liệt kê và điều khiển cửa sổ của các app. Cần quyền Trợ năng.
@MainActor
enum WindowCatalog {
    /// Số cửa sổ tối đa hiện trong bảng (5 cột × 4 hàng).
    static let maxItems = 20

    /// Cửa sổ ở Space hiện tại, sắp theo thứ tự trước–sau (dùng gần nhất đứng đầu);
    /// cửa sổ đã thu nhỏ xếp cuối.
    static func currentWindows() -> [WindowItem] {
        let myPID = ProcessInfo.processInfo.processIdentifier

        // Thứ tự trước–sau lấy từ WindowServer. Chỉ đọc mã và lớp cửa sổ nên không cần quyền Ghi màn hình.
        var order: [CGWindowID] = []
        if let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                 kCGNullWindowID) as? [[String: Any]] {
            for info in list {
                guard let layer = info[kCGWindowLayer as String] as? Int, layer == 0,
                      let number = info[kCGWindowNumber as String] as? CGWindowID else { continue }
                order.append(number)
            }
        }
        let rank = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })

        var visible: [WindowItem] = []
        var minimized: [WindowItem] = []
        for app in NSWorkspace.shared.runningApplications {
            guard app.activationPolicy == .regular, !app.isTerminated, app.processIdentifier != myPID else { continue }
            let pid = app.processIdentifier
            let axApp = AXUIElementCreateApplication(pid)
            // App bị treo không được làm treo bảng chuyển cửa sổ.
            AXUIElementSetMessagingTimeout(axApp, 0.25)
            guard let windows = copyAttribute(axApp, kAXWindowsAttribute) as? [AXUIElement] else { continue }
            let appName = app.localizedName ?? ""
            for window in windows {
                guard (copyAttribute(window, kAXSubroleAttribute) as? String) == (kAXStandardWindowSubrole as String) else { continue }
                var windowID: CGWindowID = 0
                guard _AXUIElementGetWindow(window, &windowID) == .success, windowID != 0 else { continue }
                let isMinimized = (copyAttribute(window, kAXMinimizedAttribute) as? Bool) ?? false
                let title = (copyAttribute(window, kAXTitleAttribute) as? String) ?? ""
                let item = WindowItem(id: windowID,
                                      pid: pid,
                                      appName: appName,
                                      title: title.isEmpty ? appName : title,
                                      icon: app.icon,
                                      isMinimized: isMinimized,
                                      element: window)
                if isMinimized {
                    minimized.append(item)
                } else if rank[windowID] != nil {
                    visible.append(item)
                }
            }
        }
        visible.sort { (rank[$0.id] ?? Int.max) < (rank[$1.id] ?? Int.max) }

        let known = Set((visible + minimized).map(\.id))
        let fromDock = minimizedFromDock(excluding: known)
        minimized += fromDock
        NSLog("NotchFlow: chuyển cửa sổ: %ld đang hiện, %ld thu nhỏ (trong đó %ld lấy từ Dock)",
              visible.count, minimized.count, fromDock.count)
        return Array((visible + minimized).prefix(maxItems))
    }

    /// Cửa sổ thu nhỏ mà app không khai qua Accessibility: đọc các ô cửa sổ trong Dock,
    /// rồi ghép với danh sách cửa sổ của WindowServer theo tên để biết app và mã cửa sổ
    /// (tên cửa sổ cần quyền Ghi màn hình).
    private static func minimizedFromDock(excluding known: Set<CGWindowID>) -> [WindowItem] {
        guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else {
            return []
        }
        let dockElement = AXUIElementCreateApplication(dock.processIdentifier)
        AXUIElementSetMessagingTimeout(dockElement, 0.25)
        guard let children = copyAttribute(dockElement, kAXChildrenAttribute) as? [AXUIElement] else { return [] }

        var dockItems: [(title: String, element: AXUIElement)] = []
        for list in children where (copyAttribute(list, kAXRoleAttribute) as? String) == (kAXListRole as String) {
            let items = (copyAttribute(list, kAXChildrenAttribute) as? [AXUIElement]) ?? []
            for item in items {
                guard (copyAttribute(item, kAXSubroleAttribute) as? String) == (kAXMinimizedWindowDockItemSubrole as String),
                      let title = copyAttribute(item, kAXTitleAttribute) as? String,
                      !title.isEmpty else { continue }
                dockItems.append((title: title, element: item))
            }
        }
        guard !dockItems.isEmpty else { return [] }

        var regular: [pid_t: NSRunningApplication] = [:]
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            regular[app.processIdentifier] = app
        }

        // Cửa sổ không nằm trên màn hình, có tên, thuộc app thường.
        var offscreen: [String: [(id: CGWindowID, pid: pid_t)]] = [:]
        if let list = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements],
                                                 kCGNullWindowID) as? [[String: Any]] {
            for info in list {
                guard let layer = info[kCGWindowLayer as String] as? Int, layer == 0,
                      let number = info[kCGWindowNumber as String] as? CGWindowID, !known.contains(number),
                      let pid = info[kCGWindowOwnerPID as String] as? pid_t, regular[pid] != nil,
                      let name = info[kCGWindowName as String] as? String, !name.isEmpty else { continue }
                let onscreen = (info[kCGWindowIsOnscreen as String] as? Bool) ?? false
                if onscreen { continue }
                offscreen[name, default: []].append((id: number, pid: pid))
            }
        }

        var result: [WindowItem] = []
        for dockItem in dockItems {
            guard var candidates = offscreen[dockItem.title], !candidates.isEmpty else { continue }
            let match = candidates.removeFirst()
            offscreen[dockItem.title] = candidates
            let app = regular[match.pid]
            result.append(WindowItem(id: match.id,
                                     pid: match.pid,
                                     appName: app?.localizedName ?? "",
                                     title: dockItem.title,
                                     icon: app?.icon,
                                     isMinimized: true,
                                     element: dockItem.element,
                                     viaDock: true))
        }
        return result
    }

    // MARK: - Hành động

    /// Đưa đúng cửa sổ này lên trước (mở lại nếu đang thu nhỏ) và chuyển sang app của nó.
    static func focus(_ item: WindowItem) {
        if item.viaDock {
            // Giống người dùng bấm vào ô cửa sổ trong Dock: macOS tự mở lại và chuyển sang app.
            AXUIElementPerformAction(item.element, kAXPressAction as CFString)
            return
        }
        let app = NSRunningApplication(processIdentifier: item.pid)
        if item.isMinimized {
            // Cửa sổ đang ở Dock: chuyển sang app trước, bỏ thu nhỏ, rồi đợi hiệu ứng bung ra
            // xong mới đưa lên trước. Nếu đưa lên ngay, macOS thường bỏ qua lệnh.
            app?.unhide()
            app?.activate(options: [])
            AXUIElementSetAttributeValue(item.element, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 300_000_000)
                raise(item)
            }
            return
        }
        raise(item)
    }

    private static func raise(_ item: WindowItem) {
        AXUIElementPerformAction(item.element, kAXRaiseAction as CFString)
        AXUIElementSetAttributeValue(item.element, kAXMainAttribute as CFString, kCFBooleanTrue)
        AXUIElementSetAttributeValue(item.element, kAXFocusedAttribute as CFString, kCFBooleanTrue)
        let axApp = AXUIElementCreateApplication(item.pid)
        AXUIElementSetAttributeValue(axApp, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
        NSRunningApplication(processIdentifier: item.pid)?.activate(options: [])
    }

    /// Bấm nút đóng (đỏ) của cửa sổ, như người dùng tự bấm: app vẫn hỏi lưu nếu cần.
    static func close(_ item: WindowItem) {
        guard !item.viaDock, let button = copyAttribute(item.element, kAXCloseButtonAttribute) else { return }
        AXUIElementPerformAction(button as! AXUIElement, kAXPressAction as CFString)
    }

    static func minimize(_ item: WindowItem) {
        AXUIElementSetAttributeValue(item.element, kAXMinimizedAttribute as CFString, kCFBooleanTrue)
    }

    /// Thoát app một cách bình thường (app vẫn hỏi lưu nếu cần), không buộc dừng.
    static func quitApp(of item: WindowItem) {
        NSRunningApplication(processIdentifier: item.pid)?.terminate()
    }

    // MARK: - Nội bộ

    private static func copyAttribute(_ element: AXUIElement, _ attribute: String) -> AnyObject? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return value
    }
}
