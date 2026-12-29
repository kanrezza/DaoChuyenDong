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
    /// để ⌥Tab nhanh luôn về đúng cửa sổ vừa dùng trước đó. Cửa sổ chưa dùng từ lúc mở Đảo Chuyển Động xếp sau:
    /// Space hiện tại theo thứ tự trước–sau, rồi Space khác, rồi cửa sổ đang thu nhỏ. Cửa sổ thu nhỏ đã dùng thì
    /// cũng xếp theo lần dùng như mọi cửa sổ khác.
    /// `screen`: chỉ lấy cửa sổ nằm ở màn này (Cài đặt → Nhiều màn → ⌥Tab màn này).
    static func currentWindows(onlyOn screen: NSScreen? = nil) -> [WindowItem] {
        let started = DispatchTime.now().uptimeNanoseconds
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
        NSLog("chuyển cửa sổ: %ld đang hiện, %ld ở Space khác, %ld thu nhỏ (trong đó %ld lấy từ Dock), mất %ld ms",
              visible.count, otherSpaces.count, minimized.count, fromDock.count,
              Int((DispatchTime.now().uptimeNanoseconds - started) / 1_000_000))
        var ordered = byRecency(visible + otherSpaces + minimized)
        if let screen {
            ordered = only(ordered, on: screen)
        }
        return Array(ordered.prefix(maxItems))
    }

    // MARK: - Nhiều màn hình

    /// Giữ cửa sổ có phần lớn diện tích nằm ở màn này. Không biết khung cửa sổ (hiếm) thì vẫn giữ.
    private static func only(_ items: [WindowItem], on screen: NSScreen) -> [WindowItem] {
        guard let target = screen.displayID else { return items }
        var bounds: [CGWindowID: CGRect] = [:]
        if let list = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] {
            for info in list {
                guard let number = info[kCGWindowNumber as String] as? CGWindowID,
                      let dictionary = info[kCGWindowBounds as String] as? NSDictionary,
                      let rect = CGRect(dictionaryRepresentation: dictionary as CFDictionary) else { continue }
                bounds[number] = rect
            }
        }
        let screens = NSScreen.screens
        return items.filter { item in
            guard let rect = bounds[item.id], let owner = mainScreen(of: rect, among: screens) else { return true }
            return owner.displayID == target
        }
    }

    /// Màn chứa phần lớn khung này (toạ độ gốc trên trái như CGWindowList / Accessibility).
    private static func mainScreen(of rect: CGRect, among screens: [NSScreen]) -> NSScreen? {
        var best: (screen: NSScreen, area: CGFloat)?
        for screen in screens {
            let overlap = screen.cgFrame.intersection(rect)
            guard !overlap.isNull else { continue }
            let area = overlap.width * overlap.height
            if area > (best?.area ?? 0) {
                best = (screen, area)
            }
        }
        return best?.screen
    }

    /// Đẩy cửa sổ sang màn kế bên (trái sang phải, hết thì quay về màn đầu), giữ vị trí tương đối trong màn.
    /// Cửa sổ đang lấp đầy màn cũ thì lấp đầy màn mới; to hơn màn mới thì thu cho vừa.
    /// Trả false nếu không đẩy được: đang thu nhỏ, đang toàn màn hình, ở Space khác, hay chỉ có một màn.
    static func moveToNextScreen(_ item: WindowItem) -> Bool {
        guard !item.viaDock, !item.isMinimized, !item.onOtherSpace, let element = item.element else { return false }
        if (copyAttribute(element, "AXFullScreen") as? Bool) == true { return false }
        guard let position = pointAttribute(element, kAXPositionAttribute),
              let size = sizeAttribute(element, kAXSizeAttribute) else { return false }
        let screens = NSScreen.screens.sorted {
            $0.frame.minX != $1.frame.minX ? $0.frame.minX < $1.frame.minX : $0.frame.minY < $1.frame.minY
        }
        guard screens.count > 1 else { return false }
        let frame = CGRect(origin: position, size: size)
        let source = mainScreen(of: frame, among: screens) ?? screens[0]
        let index = screens.firstIndex(of: source) ?? 0
        let target = screens[(index + 1) % screens.count]
        let from = source.cgVisibleFrame
        let to = target.cgVisibleFrame

        let filled = abs(size.width - from.width) < 12 && abs(size.height - from.height) < 12
        let newSize = filled
            ? to.size
            : CGSize(width: min(size.width, to.width), height: min(size.height, to.height))
        // Vị trí tương đối: cửa sổ đang ở đâu trong phần trống của màn cũ thì đặt ở chỗ tương ứng trên màn mới.
        func fraction(_ offset: CGFloat, _ free: CGFloat) -> CGFloat {
            free > 1 ? min(max(offset / free, 0), 1) : 0.5
        }
        let fx = fraction(position.x - from.minX, from.width - size.width)
        let fy = fraction(position.y - from.minY, from.height - size.height)
        let origin = CGPoint(x: (to.minX + max(0, to.width - newSize.width) * fx).rounded(),
                             y: (to.minY + max(0, to.height - newSize.height) * fy).rounded())

        // Đổi cỡ, đặt chỗ, rồi đổi cỡ lần nữa: app hay giới hạn cỡ theo màn đang đứng, sang màn mới mới đặt được đủ.
        setSize(element, newSize)
        setPoint(element, origin)
        setSize(element, newSize)
        return true
    }

    private static func pointAttribute(_ element: AXUIElement, _ attribute: String) -> CGPoint? {
        guard let raw = copyAttribute(element, attribute), CFGetTypeID(raw) == AXValueGetTypeID() else { return nil }
        var point = CGPoint.zero
        return AXValueGetValue(raw as! AXValue, .cgPoint, &point) ? point : nil
    }

    private static func sizeAttribute(_ element: AXUIElement, _ attribute: String) -> CGSize? {
        guard let raw = copyAttribute(element, attribute), CFGetTypeID(raw) == AXValueGetTypeID() else { return nil }
        var size = CGSize.zero
        return AXValueGetValue(raw as! AXValue, .cgSize, &size) ? size : nil
    }

    private static func setPoint(_ element: AXUIElement, _ point: CGPoint) {
        var value = point
        guard let axValue = AXValueCreate(.cgPoint, &value) else { return }
        AXUIElementSetAttributeValue(element, kAXPositionAttribute as CFString, axValue)
    }

    private static func setSize(_ element: AXUIElement, _ size: CGSize) {
        var value = size
        guard let axValue = AXValueCreate(.cgSize, &value) else { return }
        AXUIElementSetAttributeValue(element, kAXSizeAttribute as CFString, axValue)
    }

    /// Cửa sổ đã dùng từ lúc mở Đảo Chuyển Động: dùng gần nhất đứng đầu. Cửa sổ chưa dùng giữ thứ tự sẵn có, xếp sau.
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
        // Cửa sổ lại thấy được qua Accessibility (đang hiện hoặc thu nhỏ) thì không còn là "không tới được".
        unreachable.subtract(known)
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
                  !unreachable.contains(number),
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

    /// Lần chuyển hiện tại: bấm ⌥Tab lần mới thì bỏ các lần thử lại của lần trước.
    private static var focusGeneration = 0

    /// Đưa đúng cửa sổ này lên trước (mở lại nếu đang thu nhỏ) và chuyển sang app của nó.
    static func focus(_ item: WindowItem) {
        focusGeneration += 1
        let generation = focusGeneration
        let started = DispatchTime.now().uptimeNanoseconds
        let origin = currentFocus()
        WindowRecency.shared.beginSwitch(to: item.id, pid: item.pid)
        if item.viaDock, let element = item.element {
            // Giống người dùng bấm vào ô cửa sổ trong Dock: macOS tự mở lại và chuyển sang app.
            AXUIElementPerformAction(element, kAXPressAction as CFString)
            return
        }
        let app = NSRunningApplication(processIdentifier: item.pid)
        if app?.isHidden == true {
            app?.unhide()
        }
        if item.isMinimized, let element = item.element {
            // Cửa sổ đang ở Dock: bỏ thu nhỏ, đợi hiệu ứng bung ra xong mới đưa lên trước
            // (đưa lên ngay thì macOS thường bỏ qua lệnh).
            AXUIElementSetAttributeValue(element, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 300_000_000)
                guard generation == focusGeneration else { return }
                bringForward(item, attempt: 1, generation: generation, started: started, origin: origin)
            }
            return
        }
        bringForward(item, attempt: 1, generation: generation, started: started, origin: origin)
    }

    /// Cửa sổ ở Space khác đã thử 3 lần không tới được (thường là cửa sổ app giấu đi chứ không đóng, như Zalo khi
    /// bấm nút đóng): ẩn khỏi bảng cho tới khi Accessibility thấy lại nó, để không bấm vào hoài mà không đi đâu.
    private static var unreachable: Set<CGWindowID> = []

    /// Cách AltTab làm: tìm phần tử Accessibility của cửa sổ, nhờ WindowServer (SkyLight) làm đúng cửa sổ đó thành
    /// cửa sổ chính của app, rồi "raise" nó; macOS tự chuyển sang Space của nó (kể cả Space toàn màn hình).
    /// Không dùng NSRunningApplication.activate(): từ macOS 14 app chạy nền gọi thì macOS hay lờ đi.
    ///
    /// Sau đó kiểm tra lại, chưa tới thì thử lại, tối đa 3 lần. Trượt sang Space khác mất gần 1 giây, nên chỉ kiểm
    /// tra khi đã trượt xong: kiểm tra sớm thì ra lệnh chuyển lần nữa giữa lúc đang trượt, màn hình bị giật.
    private static func bringForward(_ item: WindowItem, attempt: Int, generation: Int, started: UInt64,
                                     origin: FocusPoint?) {
        Task { @MainActor in
            if item.onOtherSpace, NSWorkspace.shared.frontmostApplication?.processIdentifier == item.pid {
                // App của cửa sổ đang ở trước mặt (cửa sổ Zalo này → cửa sổ Zalo kia ở Space khác): kích hoạt lại
                // chính nó thì macOS đứng yên. Đưa tạm Đảo Chuyển Động lên trước để macOS coi là đổi app.
                SpaceSupport.focusSelf()
                try? await Task.sleep(nanoseconds: 50_000_000)
                guard generation == focusGeneration else { return }
            }
            var element = item.element
            if element == nil {
                if item.onOtherSpace {
                    element = cachedElement(for: item.id)
                    if element == nil {
                        // Accessibility không trả cửa sổ ở Space khác: dò theo cách AltTab, ngoài luồng giao diện
                        // để bảng và hiệu ứng không bị khựng.
                        let pid = item.pid, windowID = item.id
                        let found = await Task.detached(priority: .userInitiated) {
                            ElementBox(element: searchWindowElement(pid: pid, windowID: windowID))
                        }.value.element
                        guard generation == focusGeneration else { return }
                        if let found { remember(found, for: windowID) }
                        element = found
                    }
                } else {
                    element = findElement(of: item)
                }
            }
            // Lệnh đưa lên (kèm hai bản ghi làm cửa sổ chính) và lệnh raise đi liền nhau, như AltTab. Thiếu hai bản
            // ghi đó thì từ app toàn màn hình (Brave, YouTube…) macOS kích hoạt app đích mà không chuyển Space.
            // (Cửa sổ lấp đầy màn hình tự co lại là lỗi của macOS 26: bấm từ Dock cũng bị.)
            let viaSkyLight = SpaceSupport.focus(windowID: item.id, pid: item.pid, makeKey: true)
            if let element {
                raise(element)
            } else if item.onOtherSpace {
                NSLog("⌥Tab: không tìm được phần tử Accessibility của cửa sổ %u (%@) ở Space khác",
                      item.id, item.appName)
            }
            if !viaSkyLight {
                makeFrontmost(item.pid)
            }
            let wait: UInt64 = item.onOtherSpace ? 800_000_000 : 200_000_000
            try? await Task.sleep(nanoseconds: wait)
            guard generation == focusGeneration else { return }
            if isFocused(item) {
                let elapsed = Int((DispatchTime.now().uptimeNanoseconds - started) / 1_000_000)
                NSLog("⌥Tab: tới %@ (kiểm tra sau %ld ms, lần thử %ld)", item.appName, elapsed, attempt)
                WindowRecency.shared.endSwitch(reached: true)
                return
            }
            let front = NSWorkspace.shared.frontmostApplication?.localizedName ?? "?"
            guard attempt < 3 else {
                NSLog("⌥Tab: không chuyển được tới %@ (cửa sổ %u, Space khác: %@), đang ở %@",
                      item.appName, item.id, item.onOtherSpace ? "có" : "không", front)
                // Chỉ giấu cửa sổ không tìm thấy qua Accessibility (cửa sổ app giấu đi, như Zalo khi bấm nút đóng).
                // Cửa sổ thật mà lần này macOS không chịu chuyển Space thì vẫn để trong bảng.
                if item.onOtherSpace, element == nil {
                    unreachable.insert(item.id)
                }
                // Màn hình vẫn đứng ở chỗ cũ mà bàn phím có thể đang ở app đích (gõ chữ, Esc đi vào một app không
                // nhìn thấy): trả focus về cửa sổ người dùng đang thấy.
                if !isOnScreen(item.id), let origin {
                    restoreFocus(origin)
                }
                WindowRecency.shared.endSwitch(reached: false)
                return
            }
            NSLog("⌥Tab: chưa tới %@ (đang ở %@), thử lại lần %ld", item.appName, front, attempt + 1)
            bringForward(item, attempt: attempt + 1, generation: generation, started: started, origin: origin)
        }
    }

    /// Cửa sổ đã ở trước mặt chưa: đúng app đang dùng, cửa sổ đang hiện trên màn hình (đã sang đúng Space)
    /// và là cửa sổ đang focus. Chỉ xét app đang dùng thì không đủ: app có thể được kích hoạt mà màn hình
    /// vẫn đứng ở Space cũ, người dùng không thấy gì thay đổi.
    private static func isFocused(_ item: WindowItem) -> Bool {
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == item.pid,
              isOnScreen(item.id) else { return false }
        let app = AXUIElementCreateApplication(item.pid)
        AXUIElementSetMessagingTimeout(app, 0.25)
        guard let focused = copyAttribute(app, kAXFocusedWindowAttribute),
              CFGetTypeID(focused) == AXUIElementGetTypeID() else {
            // Không đọc được cửa sổ focus: đúng app là đủ.
            return true
        }
        return axWindowID(focused as! AXUIElement) == item.id
    }

    private static func isOnScreen(_ windowID: CGWindowID) -> Bool {
        guard let info = CGWindowListCopyWindowInfo([.optionIncludingWindow], windowID) as? [[String: Any]],
              let window = info.first else { return false }
        return (window[kCGWindowIsOnscreen as String] as? Bool) == true
    }

    /// Phần tử đã dò được, để lần sau chuyển tới cùng cửa sổ không phải dò lại.
    private static var bruteForceCache: [CGWindowID: AXUIElement] = [:]

    private static func cachedElement(for windowID: CGWindowID) -> AXUIElement? {
        guard let cached = bruteForceCache[windowID] else { return nil }
        if axWindowID(cached) == windowID {
            return cached
        }
        bruteForceCache[windowID] = nil
        return nil
    }

    private static func remember(_ element: AXUIElement, for windowID: CGWindowID) {
        if bruteForceCache.count > 100 {
            bruteForceCache.removeAll()
        }
        bruteForceCache[windowID] = element
    }

    /// Phần tử Accessibility của cửa sổ (chỉ thấy được khi cửa sổ ở Space hiện tại, ví dụ sau khi đã chuyển Space).
    private static func findElement(of item: WindowItem) -> AXUIElement? {
        findElement(pid: item.pid, windowID: item.id)
    }

    private static func findElement(pid: pid_t, windowID: CGWindowID) -> AXUIElement? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.25)
        guard let windows = copyAttribute(app, kAXWindowsAttribute) as? [AXUIElement] else { return nil }
        return windows.first { axWindowID($0) == windowID }
    }

    /// Chỗ người dùng đang đứng: app ở trước mặt và cửa sổ đang focus của nó (nếu có).
    struct FocusPoint {
        let pid: pid_t
        let window: CGWindowID?
    }

    private static func currentFocus() -> FocusPoint? {
        guard let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return nil }
        let pid = app.processIdentifier
        let axApp = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(axApp, 0.2)
        var window: CGWindowID?
        if let focused = copyAttribute(axApp, kAXFocusedWindowAttribute),
           CFGetTypeID(focused) == AXUIElementGetTypeID() {
            window = axWindowID(focused as! AXUIElement)
        }
        return FocusPoint(pid: pid, window: window)
    }

    /// Trả focus về cửa sổ trước khi chuyển (đang hiện trên màn hình), để bàn phím khớp với thứ người dùng thấy.
    private static func restoreFocus(_ origin: FocusPoint) {
        guard let window = origin.window, isOnScreen(window) else {
            makeFrontmost(origin.pid)
            return
        }
        if !SpaceSupport.focus(windowID: window, pid: origin.pid, makeKey: true) {
            makeFrontmost(origin.pid)
        }
        if let element = findElement(pid: origin.pid, windowID: window) {
            raise(element)
        }
        NSLog("⌥Tab: trả focus về cửa sổ %u đang hiện trên màn hình", window)
    }

    private static func raise(_ element: AXUIElement) {
        AXUIElementPerformAction(element, kAXRaiseAction as CFString)
        AXUIElementSetAttributeValue(element, kAXMainAttribute as CFString, kCFBooleanTrue)
        AXUIElementSetAttributeValue(element, kAXFocusedAttribute as CFString, kCFBooleanTrue)
    }

    /// Dự phòng khi bản macOS này không có hàm SkyLight.
    private static func makeFrontmost(_ pid: pid_t) {
        let axApp = AXUIElementCreateApplication(pid)
        AXUIElementSetAttributeValue(axApp, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
        NSRunningApplication(processIdentifier: pid)?.activate(options: [])
    }

    /// Bấm nút đóng (đỏ) của cửa sổ, như người dùng tự bấm: app vẫn hỏi lưu nếu cần.
    static func close(_ item: WindowItem) {
        guard !item.viaDock, let element = item.element,
              let button = copyAttribute(element, kAXCloseButtonAttribute),
              CFGetTypeID(button) == AXUIElementGetTypeID() else { return }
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

/// Chở phần tử Accessibility từ luồng phụ về luồng giao diện.
private struct ElementBox: @unchecked Sendable {
    let element: AXUIElement?
}

private typealias RemoteTokenFunction = @convention(c) (CFData) -> Unmanaged<AXUIElement>?
/// Hàm riêng của macOS (AltTab dùng): tạo phần tử Accessibility từ "mã từ xa" của app.
private let createWithRemoteToken: RemoteTokenFunction? = DynamicSymbol.load(["_AXUIElementCreateWithRemoteToken"])

/// Phần tử Accessibility của một cửa sổ ở Space khác. Mã từ xa = pid + "coco" + số thứ tự phần tử; thử lần lượt các
/// số thứ tự tới khi gặp đúng cửa sổ. Chạy ngoài luồng giao diện, tối đa khoảng 0,4 giây (app nhiều phần tử như TV
/// cần dò xa hơn).
private func searchWindowElement(pid: pid_t, windowID: CGWindowID) -> AXUIElement? {
    guard let createWithRemoteToken else { return nil }
    var token = Data(count: 20)
    token.replaceSubrange(0..<4, with: withUnsafeBytes(of: pid) { Data($0) })
    token.replaceSubrange(8..<12, with: withUnsafeBytes(of: UInt32(0x636f_636f)) { Data($0) })
    let deadline = DispatchTime.now().uptimeNanoseconds + 400_000_000
    for elementID in UInt64(0)..<10_000 {
        token.replaceSubrange(12..<20, with: withUnsafeBytes(of: elementID) { Data($0) })
        if let element = createWithRemoteToken(token as CFData)?.takeRetainedValue() {
            AXUIElementSetMessagingTimeout(element, 0.05)
            if axWindowID(element) == windowID {
                return element
            }
        }
        if DispatchTime.now().uptimeNanoseconds > deadline {
            break
        }
    }
    return nil
}
