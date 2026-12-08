import AppKit
import ApplicationServices

/// Hàm riêng của macOS (AltTab cũng dùng): lấy mã cửa sổ (CGWindowID) từ một phần tử Accessibility.
@_silgen_name("_AXUIElementGetWindow")
private func _AXUIElementGetWindow(_ element: AXUIElement, _ windowID: UnsafeMutablePointer<CGWindowID>) -> AXError

/// Mã cửa sổ (CGWindowID) của một phần tử Accessibility; nil nếu không phải cửa sổ.
func axWindowID(_ element: AXUIElement) -> CGWindowID? {
    var windowID: CGWindowID = 0
    guard _AXUIElementGetWindow(element, &windowID) == .success, windowID != 0 else { return nil }
    return windowID
}

struct WindowItem: Identifiable {
    let id: CGWindowID
    let pid: pid_t
    let appName: String
    let title: String
    let icon: NSImage?
    var isMinimized: Bool
    /// Phần tử Accessibility của cửa sổ; nil với cửa sổ ở Space khác chỉ biết qua WindowServer.
    let element: AXUIElement?
    /// true khi `element` là ô của cửa sổ này trong Dock: một số app của Apple (Terminal, Cài đặt…)
    /// không khai cửa sổ đã thu nhỏ qua Accessibility, nên phải mở lại bằng cách "bấm" ô trong Dock.
    var viaDock = false
    /// Cửa sổ ở Space khác (hoặc của app đang ẩn): không có trên màn hình lúc mở bảng.
    var onOtherSpace = false
}

/// Liệt kê và điều khiển cửa sổ của các app. Cần quyền Trợ năng.
@MainActor
enum WindowCatalog {
    /// Số cửa sổ tối đa hiện trong bảng (5 cột × 4 hàng).
    static let maxItems = 20

    /// Xếp theo lần dùng gần nhất (WindowRecency), kể cả cửa sổ ở Space khác / app đang toàn màn hình,
    /// để ⌥Tab nhanh luôn về đúng cửa sổ vừa dùng trước đó. Cửa sổ chưa dùng từ lúc mở NotchFlow xếp sau:
    /// Space hiện tại theo thứ tự trước–sau, rồi Space khác. Cửa sổ đã thu nhỏ xếp cuối.
    static func currentWindows() -> [WindowItem] {
        let myPID = ProcessInfo.processInfo.processIdentifier
        _ = SpaceSupport.logStatusOnce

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
        var otherSpaces: [WindowItem] = []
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
                guard let windowID = axWindowID(window) else { continue }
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
                } else if app.isHidden || SpaceSupport.isOnSomeSpace(windowID) {
                    // Không trên màn hình mà cũng không thu nhỏ: app đang ẩn (⌘H) hoặc cửa sổ ở Space khác.
                    var other = item
                    other.onOtherSpace = true
                    otherSpaces.append(other)
                }
            }
        }
        visible.sort { (rank[$0.id] ?? Int.max) < (rank[$1.id] ?? Int.max) }

        var known = Set((visible + minimized + otherSpaces).map(\.id))
        let fromDock = minimizedFromDock(excluding: known)
        minimized += fromDock
        known.formUnion(fromDock.map(\.id))
        // Accessibility không thấy cửa sổ ở Space khác: lấy thêm từ WindowServer.
        otherSpaces += windowsOnOtherSpaces(excluding: known, myPID: myPID)
        NSLog("NotchFlow: chuyển cửa sổ: %ld đang hiện, %ld ở Space khác, %ld thu nhỏ (trong đó %ld lấy từ Dock)",
              visible.count, otherSpaces.count, minimized.count, fromDock.count)
        return Array((byRecency(visible + otherSpaces) + minimized).prefix(maxItems))
    }

    /// Cửa sổ đã dùng từ lúc mở NotchFlow: dùng gần nhất đứng đầu. Cửa sổ chưa dùng giữ thứ tự sẵn có, xếp sau.
    private static func byRecency(_ items: [WindowItem]) -> [WindowItem] {
        let rank = WindowRecency.shared.ranks()
        return items.enumerated().sorted { a, b in
            switch (rank[a.element.id], rank[b.element.id]) {
            case let (x?, y?): return x < y
            case (_?, nil): return true
            case (nil, _?): return false
            case (nil, nil): return a.offset < b.offset
            }
        }.map(\.element)
    }

    /// Cửa sổ thật ở Space khác mà Accessibility không trả về: lớp 0, đủ lớn, không hiện trên màn hình,
    /// thuộc app thường và thuộc một Space nào đó (loại cửa sổ ẩn app giữ sẵn trong bộ nhớ).
    /// Thứ tự giữ theo WindowServer (gần như trước–sau trên mọi Space).
    private static func windowsOnOtherSpaces(excluding known: Set<CGWindowID>, myPID: pid_t) -> [WindowItem] {
        guard SpaceSupport.canListOtherSpaces,
              let list = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements],
                                                    kCGNullWindowID) as? [[String: Any]] else { return [] }
        var regular: [pid_t: NSRunningApplication] = [:]
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            regular[app.processIdentifier] = app
        }
        var result: [WindowItem] = []
        var seen = known
        for info in list {
            guard let layer = info[kCGWindowLayer as String] as? Int, layer == 0,
                  let number = info[kCGWindowNumber as String] as? CGWindowID, !seen.contains(number),
                  let pid = info[kCGWindowOwnerPID as String] as? pid_t, pid != myPID,
                  let app = regular[pid] else { continue }
            if (info[kCGWindowIsOnscreen as String] as? Bool) == true { continue }
            if let alpha = info[kCGWindowAlpha as String] as? Double, alpha <= 0 { continue }
            var bounds = CGRect.zero
            if let dictionary = info[kCGWindowBounds as String] as? NSDictionary {
                bounds = CGRect(dictionaryRepresentation: dictionary as CFDictionary) ?? .zero
            }
            guard bounds.width >= 120, bounds.height >= 80, SpaceSupport.isOnSomeSpace(number) else { continue }
            let name = (info[kCGWindowName as String] as? String) ?? ""
            // Cửa sổ thật luôn có tên (tiêu đề trang, tên file…). Cửa sổ không tên thường là cửa sổ phụ ẩn
            // (Chrome/Brave giữ vài cái), hiện ra chỉ gây nhầm. Tên cần quyền Ghi màn hình mới đọc được.
            if name.isEmpty, Permissions.screenRecording { continue }
            seen.insert(number)
            let appName = app.localizedName ?? ""
            result.append(WindowItem(id: number,
                                     pid: pid,
                                     appName: appName,
                                     title: name.isEmpty ? appName : name,
                                     icon: app.icon,
                                     isMinimized: false,
                                     element: nil,
                                     onOtherSpace: true))
        }
        return result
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
        if item.viaDock, let element = item.element {
            // Giống người dùng bấm vào ô cửa sổ trong Dock: macOS tự mở lại và chuyển sang app.
            AXUIElementPerformAction(element, kAXPressAction as CFString)
            return
        }
        let app = NSRunningApplication(processIdentifier: item.pid)
        if item.onOtherSpace {
            // Ở Space khác / app đang ẩn: nhờ WindowServer đưa đúng cửa sổ lên, macOS tự chuyển Space.
            app?.unhide()
            if !SpaceSupport.focus(windowID: item.id, pid: item.pid) {
                app?.activate(options: [.activateAllWindows])
            }
            if item.element != nil {
                // Có phần tử Accessibility (app đang ẩn): đợi chuyển xong rồi đưa lên trước cho chắc.
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 250_000_000)
                    raise(item)
                }
            }
            return
        }
        if item.isMinimized, let element = item.element {
            // Cửa sổ đang ở Dock: chuyển sang app trước, bỏ thu nhỏ, rồi đợi hiệu ứng bung ra
            // xong mới đưa lên trước. Nếu đưa lên ngay, macOS thường bỏ qua lệnh.
            app?.unhide()
            app?.activate(options: [])
            AXUIElementSetAttributeValue(element, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 300_000_000)
                raise(item)
            }
            return
        }
        raise(item)
    }

    private static func raise(_ item: WindowItem) {
        if let element = item.element {
            AXUIElementPerformAction(element, kAXRaiseAction as CFString)
            AXUIElementSetAttributeValue(element, kAXMainAttribute as CFString, kCFBooleanTrue)
            AXUIElementSetAttributeValue(element, kAXFocusedAttribute as CFString, kCFBooleanTrue)
        }
        let axApp = AXUIElementCreateApplication(item.pid)
        AXUIElementSetAttributeValue(axApp, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
        NSRunningApplication(processIdentifier: item.pid)?.activate(options: [])
    }

    /// Bấm nút đóng (đỏ) của cửa sổ, như người dùng tự bấm: app vẫn hỏi lưu nếu cần.
    static func close(_ item: WindowItem) {
        guard !item.viaDock, let element = item.element,
              let button = copyAttribute(element, kAXCloseButtonAttribute) else { return }
        AXUIElementPerformAction(button as! AXUIElement, kAXPressAction as CFString)
    }

    static func minimize(_ item: WindowItem) {
        guard !item.viaDock, let element = item.element else { return }
        AXUIElementSetAttributeValue(element, kAXMinimizedAttribute as CFString, kCFBooleanTrue)
    }

    /// Đóng / thu nhỏ thẳng được không (cần phần tử Accessibility của chính cửa sổ đó).
    static func canControl(_ item: WindowItem) -> Bool {
        !item.viaDock && item.element != nil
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
