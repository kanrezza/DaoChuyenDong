import AppKit
import ApplicationServices
import ImageIO

/// Ảnh chụp / bản ghi màn hình của macOS (⌘⇧3, ⌘⇧4, ⌘⇧5).
enum ScreenCaptureFiles {
    /// Nơi macOS lưu ảnh chụp: Cài đặt trong ⌘⇧5 → Tuỳ chọn → Lưu vào. Mặc định là Màn hình nền.
    static func folder() -> URL {
        if let path = CFPreferencesCopyAppValue("location" as CFString, "com.apple.screencapture" as CFString) as? String,
           !path.isEmpty {
            let expanded = (path as NSString).expandingTildeInPath
            var isDirectory: ObjCBool = false
            if FileManager.default.fileExists(atPath: expanded, isDirectory: &isDirectory), isDirectory.boolValue {
                return URL(fileURLWithPath: expanded, isDirectory: true)
            }
        }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop", isDirectory: true)
    }

    /// macOS đánh dấu ảnh chụp màn hình bằng thuộc tính mở rộng kMDItemIsScreenCapture (không phụ thuộc
    /// ngôn ngữ của tên file). Dự phòng: tên file mặc định tiếng Anh / tiếng Việt.
    static func isCapture(_ url: URL) -> Bool {
        if getxattr(url.path, "com.apple.metadata:kMDItemIsScreenCapture", nil, 0, 0, 0) >= 0 {
            return true
        }
        let name = url.lastPathComponent.lowercased()
        return ["screenshot", "screen recording", "ảnh màn hình", "bản ghi màn hình"].contains { name.hasPrefix($0) }
    }

    static func isMovie(_ url: URL) -> Bool {
        ["mov", "mp4"].contains(url.pathExtension.lowercased())
    }

    /// Ảnh nhỏ để hiện trên notch: chỉ giải mã cỡ ~160 px, không nạp cả ảnh 5K vào RAM.
    static func thumbnail(of url: URL, maxPixel: Int = 160) -> NSImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
    }

    /// Chép ảnh vào clipboard để dán vào chat (Claude, Telegram, Messages…).
    static func copyToClipboard(_ url: URL) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        if !isMovie(url), let image = NSImage(contentsOf: url) {
            pasteboard.writeObjects([image])
        } else {
            pasteboard.writeObjects([url as NSURL])
        }
    }
}

/// Đang quay màn hình bằng ⌘⇧5 (hoặc QuickTime): chấm đỏ + thời gian ở cánh trái.
///
/// macOS không có API công khai cho việc này. Cách làm: theo dõi danh sách app đang chạy (KVO, không hỏi vòng);
/// chỉ khi tiến trình chụp màn hình của macOS (screencaptureui) đang chạy mới xem mỗi giây nó có nút
/// "Dừng quay" trên menu bar không. Hết quay, tiến trình đó thoát là thôi xem.
@MainActor
final class ScreenRecordingWatcher: ObservableObject {
    @Published private(set) var startedAt: Date?

    var isRecording: Bool { startedAt != nil }

    private static let captureBundleID = "com.apple.screencaptureui"
    private var observation: NSKeyValueObservation?
    private var pollTask: Task<Void, Never>?
    private var lastLog = ""
    private var captureAppRunning = false
    /// Tham số của lệnh screencapture đang chạy (đọc một lần cho mỗi tiến trình).
    private var cliArguments: (pid: pid_t, arguments: [String])?

    func start() {
        guard observation == nil else { return }
        observation = NSWorkspace.shared.observe(\.runningApplications) { [weak self] _, _ in
            Task { @MainActor in
                self?.captureAppChanged()
            }
        }
        NSLog("quay màn hình: bắt đầu theo dõi")
        captureAppChanged()
    }

    /// Tiến trình chụp màn hình của macOS: theo mã gói, dự phòng theo tên file chạy.
    private static func captureApp() -> NSRunningApplication? {
        NSWorkspace.shared.runningApplications.first { app in
            app.bundleIdentifier == captureBundleID
                || app.executableURL?.lastPathComponent.lowercased() == "screencaptureui"
        }
    }

    func stop() {
        observation?.invalidate()
        observation = nil
        pollTask?.cancel()
        pollTask = nil
        if startedAt != nil { startedAt = nil }
    }

    /// Dừng quay: giống bấm ⌘⌃⎋ (phím tắt dừng quay màn hình của macOS).
    func stopRecording() {
        let source = CGEventSource(stateID: .hidSystemState)
        let escape: CGKeyCode = 0x35
        for isDown in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: escape, keyDown: isDown)
            event?.flags = [.maskCommand, .maskControl]
            event?.post(tap: .cghidEventTap)
        }
    }

    private func captureAppChanged() {
        guard observation != nil else { return }
        let app = Self.captureApp()
        if (app != nil) != captureAppRunning {
            captureAppRunning = app != nil
            NSLog("quay màn hình: screencaptureui %@", captureAppRunning ? "đang chạy" : "đã tắt")
        }
        if let app {
            guard pollTask == nil else { return }
            let pid = app.processIdentifier
            pollTask = Task { @MainActor [weak self] in
                while !Task.isCancelled {
                    self?.check(pid: pid)
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                }
            }
        } else {
            pollTask?.cancel()
            pollTask = nil
            if startedAt != nil { startedAt = nil }
        }
    }

    /// Nút "Dừng quay" là một ô trên menu bar thuộc screencaptureui: cửa sổ ở tầng thanh trạng thái (25),
    /// nằm sát mép trên, nhỏ. Thanh công cụ ⌘⇧5 lúc chưa quay nằm ở dưới màn hình nên không bị nhầm.
    private func check(pid: pid_t) {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        var recording = false
        var summary: [String] = []
        for window in list {
            guard let owner = window[kCGWindowOwnerPID as String] as? Int, owner == Int(pid) else { continue }
            let layer = window[kCGWindowLayer as String] as? Int ?? 0
            var bounds = CGRect.zero
            if let dictionary = window[kCGWindowBounds as String] as? NSDictionary {
                bounds = CGRect(dictionaryRepresentation: dictionary as CFDictionary) ?? .zero
            }
            summary.append("tầng \(layer) \(Int(bounds.minX)),\(Int(bounds.minY)) \(Int(bounds.width))×\(Int(bounds.height))")
            if layer == Int(CGWindowLevelForKey(.statusWindow)), bounds.minY <= 1, bounds.height <= 44, bounds.width <= 80 {
                recording = true
            }
        }
        // Dấu hiệu chính: nút "Dừng quay" là một ô của screencaptureui trên menu bar. macOS 26 có thể không vẽ ô đó
        // thành cửa sổ riêng của screencaptureui, nên hỏi qua Trợ năng (AXExtrasMenuBar) cho chắc.
        let extras = Self.menuBarExtrasCount(pid: pid)
        if extras > 0 {
            recording = true
        }
        summary.append("ô menu bar \(extras)")
        // Dấu hiệu phụ: lệnh /usr/sbin/screencapture chạy kèm với cờ quay video (-v / -V, có thể gộp như "-iUv").
        // Đọc tham số một lần cho mỗi tiến trình (sysctl, chỉ đọc được tiến trình của chính người dùng).
        if let cli = NSWorkspace.shared.runningApplications.first(where: { $0.executableURL?.path == "/usr/sbin/screencapture" }) {
            let cliPID = cli.processIdentifier
            if cliArguments?.pid != cliPID {
                cliArguments = (cliPID, Self.arguments(of: cliPID))
            }
            let arguments = cliArguments?.arguments ?? []
            if arguments.dropFirst().contains(where: { $0.hasPrefix("-") && !$0.hasPrefix("--") && $0.lowercased().contains("v") }) {
                recording = true
            }
            // Chỉ ghi các cờ (-v, -i…), không ghi đường dẫn file hay tên người dùng vào log hệ thống.
            let flags = arguments.dropFirst().filter { $0.hasPrefix("-") }
            summary.append("screencapture \(flags.joined(separator: " "))")
        } else {
            cliArguments = nil
        }
        // Ghi log khi các cửa sổ của screencaptureui thay đổi, để chỉnh lại nếu bản macOS mới đổi cách vẽ.
        let log = summary.joined(separator: "; ")
        if log != lastLog {
            lastLog = log
            NSLog("quay màn hình: %@ → %@", log.isEmpty ? "(không có cửa sổ)" : log, recording ? "đang quay" : "không quay")
        }
        if recording, startedAt == nil {
            startedAt = Date()
        } else if !recording, startedAt != nil {
            startedAt = nil
        }
    }

    /// Số ô mà app đặt trên menu bar (bên phải), đọc qua Trợ năng. Cần quyền Trợ năng (Đảo Chuyển Động đã có cho ⌥Tab).
    private static func menuBarExtrasCount(pid: pid_t) -> Int {
        let app = AXUIElementCreateApplication(pid)
        var barValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, "AXExtrasMenuBar" as CFString, &barValue) == .success,
              let barValue, CFGetTypeID(barValue) == AXUIElementGetTypeID() else { return 0 }
        let bar = barValue as! AXUIElement
        var childrenValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(bar, kAXChildrenAttribute as CFString, &childrenValue) == .success,
              let children = childrenValue as? [AXUIElement] else { return 0 }
        return children.count
    }

    /// Tham số dòng lệnh của một tiến trình (phần tử đầu là tên chương trình), qua sysctl KERN_PROCARGS2.
    private static func arguments(of pid: pid_t) -> [String] {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > MemoryLayout<Int32>.size else { return [] }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &buffer, &size, nil, 0) == 0, size > MemoryLayout<Int32>.size else { return [] }
        // Bố cục: argc (Int32), đường dẫn chương trình, các số 0 đệm, rồi argv[0], argv[1]… cách nhau bằng 0.
        let argc = buffer.withUnsafeBytes { $0.load(as: Int32.self) }
        var index = MemoryLayout<Int32>.size
        while index < size, buffer[index] != 0 { index += 1 }
        while index < size, buffer[index] == 0 { index += 1 }
        var arguments: [String] = []
        while arguments.count < Int(argc), index < size {
            let start = index
            while index < size, buffer[index] != 0 { index += 1 }
            arguments.append(String(decoding: buffer[start..<index], as: UTF8.self))
            index += 1
        }
        return arguments
    }
}
