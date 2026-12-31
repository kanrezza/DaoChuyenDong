import AppKit
import ApplicationServices
import Security

/// Tự kiểm tra: `open -W -n /Applications/DaoChuyenDong.app --args --self-test` (scripts/check.sh chạy sẵn).
/// Không mở giao diện, không xin quyền, không đổi gì trên máy: chỉ đo, rồi ghi báo cáo ra
/// ~/Library/Logs/DaoChuyenDong/self-test.txt (và in ra Terminal nếu chạy thẳng file trong app).
/// Mở bằng `open` để macOS tính quyền cho chính app (chạy thẳng từ Terminal thì quyền tính cho Terminal).
@MainActor
enum SelfTest {
    private enum Status: String {
        case pass = "✅"
        case warn = "⚠️ "
        case fail = "❌"
    }

    private static var lines: [String] = []
    private static var failures = 0
    private static var warnings = 0

    static var isRequested: Bool {
        CommandLine.arguments.contains("--self-test")
    }

    static var reportURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/DaoChuyenDong", isDirectory: true)
            .appendingPathComponent("self-test.txt")
    }

    /// Chạy mọi mục, ghi báo cáo, trả mã thoát: 0 nếu không mục nào hỏng.
    static func run() -> Int32 {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev"
        lines.append("Đảo Chuyển Động \(version) – tự kiểm tra")
        lines.append("macOS \(ProcessInfo.processInfo.operatingSystemVersionString), \(Date())")
        checkInstall()
        checkSignature()
        checkPermissions()
        checkPrivateAPIs()
        checkScreens()
        checkWindows()
        checkDrives()
        checkMusic()
        checkConflicts()
        checkData()
        checkLogic()
        section("Kết quả")
        lines.append("\(failures) lỗi, \(warnings) cảnh báo")
        write()
        return failures == 0 ? 0 : 1
    }

    // MARK: - Các mục

    private static func checkInstall() {
        section("Cài đặt")
        let path = Bundle.main.bundlePath
        if path.hasPrefix("/Applications/") {
            report(.pass, "Chạy từ \(path)")
        } else {
            report(.warn, "Chạy từ \(path), không phải thư mục Ứng dụng (cài bằng scripts/dev.sh run)")
        }
    }

    private static func checkSignature() {
        section("Chữ ký")
        var staticCode: SecStaticCode?
        guard SecStaticCodeCreateWithPath(Bundle.main.bundleURL as CFURL, [], &staticCode) == errSecSuccess,
              let staticCode else {
            report(.fail, "Không đọc được chữ ký của app")
            return
        }
        let validity = SecStaticCodeCheckValidity(staticCode, SecCSFlags(rawValue: UInt32(kSecCSCheckNestedCode)), nil)
        if validity == errSecSuccess {
            report(.pass, "Chữ ký còn nguyên, kể cả thư viện nhạc bên trong")
        } else {
            report(.fail, "Chữ ký không hợp lệ (mã \(validity)): có file trong app bị sửa hoặc app chưa được ký")
        }
        var info: CFDictionary?
        let infoFlags = SecCSFlags(rawValue: UInt32(kSecCSSigningInformation))
        guard SecCodeCopySigningInformation(staticCode, infoFlags, &info) == errSecSuccess,
              let dictionary = info as? [String: Any] else {
            report(.warn, "Không đọc được thông tin chữ ký")
            return
        }
        let flags = (dictionary[kSecCodeInfoFlags as String] as? NSNumber)?.uint32Value ?? 0
        if flags & 0x10000 != 0 {
            report(.pass, "Bật hardened runtime")
        } else {
            report(.warn, "Chưa bật hardened runtime (build lại bằng scripts/dev.sh run)")
        }
        if flags & 0x2 != 0 {
            report(.warn, "Ký ad-hoc: macOS có thể hỏi lại quyền sau mỗi lần build (chạy một lần scripts/make-cert.sh)")
        } else if let certificates = dictionary[kSecCodeInfoCertificates as String] as? [SecCertificate],
                  let leaf = certificates.first {
            let name = (SecCertificateCopySubjectSummary(leaf) as String?) ?? "?"
            report(.pass, "Ký bằng chứng chỉ \"\(name)\"")
        }
    }

    private static func checkPermissions() {
        section("Quyền")
        if Permissions.accessibility {
            report(.pass, "Trợ năng: đã cấp")
        } else {
            report(.warn, "Trợ năng: chưa cấp. ⌥Tab và phím âm lượng/độ sáng sẽ không chạy "
                   + "(Cài đặt hệ thống → Quyền riêng tư & Bảo mật → Trợ năng)")
        }
        if Permissions.screenRecording {
            report(.pass, "Ghi màn hình: đã cấp")
        } else {
            report(.warn, "Ghi màn hình: chưa cấp. ⌥Tab hiện biểu tượng app thay cho ảnh xem trước")
        }
    }

    private static func checkPrivateAPIs() {
        section("Hàm hệ thống app dựa vào")
        for symbol in SpaceSupport.symbolStatus {
            if symbol.available {
                report(.pass, "\(symbol.name)")
            } else {
                report(.fail, "\(symbol.name): không có trên bản macOS này, ⌥Tab sang Space khác sẽ không chạy")
            }
        }
        if PrivateCapture.isAvailable {
            report(.pass, "Chụp ảnh cửa sổ đã thu nhỏ")
        } else {
            report(.warn, "Không chụp được ảnh cửa sổ đã thu nhỏ (chỉ hiện biểu tượng app)")
        }
        if BuiltInBrightness.displayID != nil {
            if BuiltInBrightness.get() != nil {
                report(.pass, "Đọc được độ sáng màn MacBook")
            } else {
                report(.fail, "Không đọc được độ sáng màn MacBook: phím độ sáng sẽ để macOS tự xử lý")
            }
        }
    }

    private static func checkScreens() {
        section("Màn hình")
        let screens = NSScreen.screens
        for screen in screens {
            let kind = screen.isBuiltIn ? "tích hợp" : "ngoài"
            let notch = screen.notchRect != nil ? ", có notch" : ""
            report(.pass, "\(screen.localizedName) (\(kind)\(notch)) \(Int(screen.frame.width))×\(Int(screen.frame.height))")
        }
        if let target = NotchGeometry.targetScreen() {
            lines.append("   Đảo đặt ở: \(target.localizedName)")
        } else {
            report(.fail, "Không chọn được màn để đặt đảo")
        }
        let externals = DisplayList.active().filter { CGDisplayIsBuiltin($0) == 0 }
        guard !externals.isEmpty else { return }
        let started = Date()
        let ports = DDC.externalPorts()
        let responding = ports.filter { DDC.read($0.service, vcp: DDC.brightness).map { $0.max > 0 } ?? false }
        lines.append("   Cổng màn ngoài: \(ports.count) (cách cũ thấy \(DDC.externalServices().count)), "
                     + "\(responding.count) cổng trả lời DDC")
        let found = DDCMatch.match(externals.map { DDCMatch.Display(id: $0) })
        for id in externals {
            let name = DisplayList.name(for: id)
            if found[id] != nil {
                report(.pass, "\(name): chỉnh được đèn nền thật qua DDC")
            } else if ports.isEmpty {
                report(.fail, "\(name): không tìm thấy cổng màn ngoài nào trong hệ thống (lỗi của app)")
            } else {
                report(.warn, "\(name): màn không trả lời DDC (bật DDC/CI trong menu của màn, hoặc cáp/hub "
                       + "không truyền DDC). Độ sáng sẽ làm tối bằng phần mềm")
            }
        }
        lines.append("   Thử DDC mất \(Int(Date().timeIntervalSince(started) * 1000)) ms")
    }

    private static func checkWindows() {
        section("Cửa sổ (⌥Tab)")
        guard Permissions.accessibility else {
            report(.warn, "Bỏ qua: cần quyền Trợ năng")
            return
        }
        let started = Date()
        let items = WindowCatalog.currentWindows()
        let elapsed = Int(Date().timeIntervalSince(started) * 1000)
        if items.isEmpty {
            report(.warn, "Không thấy cửa sổ nào (mở vài app rồi chạy lại)")
        } else {
            let otherSpaces = items.filter(\.onOtherSpace).count
            let minimized = items.filter(\.isMinimized).count
            report(.pass, "Thấy \(items.count) cửa sổ: \(otherSpaces) ở Space khác, \(minimized) đang thu nhỏ")
        }
        if elapsed > 300 {
            report(.warn, "Đọc danh sách cửa sổ mất \(elapsed) ms (chậm: có app đang treo?)")
        } else {
            report(.pass, "Đọc danh sách cửa sổ mất \(elapsed) ms")
        }
    }

    private static func checkDrives() {
        section("Ổ cắm ngoài")
        let volumes = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil,
                                                            options: [.skipHiddenVolumes]) ?? []
        let watcher = DriveWatcher()
        let drives = volumes.compactMap { watcher.inspect($0) }
        if drives.isEmpty {
            lines.append("   Không có ổ ngoài nào đang gắn (cắm ổ rồi chạy lại để xem tốc độ)")
        }
        for drive in drives {
            let speed = drive.connection.label ?? "không rõ chuẩn kết nối"
            let kind = drive.isSolidState ? "SSD" : "ổ"
            if drive.isSlowerThanItCouldBe {
                report(.warn, "\(drive.name) (\(kind)): \(speed), chậm hơn mức ổ chạy được: thử cáp hoặc cổng khác")
            } else {
                report(.pass, "\(drive.name) (\(kind)): \(speed)")
            }
        }
    }

    private static func checkMusic() {
        section("Nhạc")
        let result = NowPlayingMonitor.selfTestHelper(timeout: 6)
        report(result.ok ? .pass : .fail, result.detail)
    }

    private static func checkConflicts() {
        section("App khác giành phím")
        let known = [("com.lwouis.alt-tab-macos", "AltTab", "⌥Tab"),
                     ("com.if.Amphetamine", "Amphetamine", "giữ máy thức"),
                     ("pro.betterdisplay.BetterDisplay", "BetterDisplay", "phím độ sáng"),
                     ("me.guillaumeb.MonitorControl", "MonitorControl", "phím độ sáng")]
        var clash = false
        for (bundleID, name, feature) in known
            where !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty {
            report(.warn, "\(name) đang chạy: có thể giành \(feature) với Đảo Chuyển Động")
            clash = true
        }
        if !clash {
            report(.pass, "Không có AltTab, Amphetamine, BetterDisplay, MonitorControl đang chạy")
        }
        let me = Bundle.main.bundleIdentifier ?? "local.daochuyendong.app"
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: me)
            .filter { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
        if running.isEmpty {
            // App chính không chạy: thử giữ ⌥Tab một lần xem có app nào khác đang giữ không.
            let keys = HotKeyCenter()
            if let id = keys.register(keyCode: 48, modifiers: 2048, handler: {}) { // Tab, ⌥
                keys.unregister(id)
                report(.pass, "Đăng ký được ⌥Tab")
            } else {
                report(.fail, "Không đăng ký được ⌥Tab: một app khác đang giữ tổ hợp này")
            }
        } else {
            lines.append("   App chính đang chạy (pid \(running[0].processIdentifier)), ⌥Tab do app đó giữ")
        }
    }

    private static func checkData() {
        section("Dữ liệu trên máy")
        let shelf = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("DaoChuyenDong/shelf.json")
        if let attributes = try? FileManager.default.attributesOfItem(atPath: shelf.path),
           let permissions = attributes[.posixPermissions] as? NSNumber {
            if permissions.intValue & 0o077 == 0 {
                report(.pass, "Kệ file: chỉ tài khoản này đọc được")
            } else {
                report(.warn, "Kệ file: người dùng khác trên máy đọc được (sẽ tự sửa ở lần lưu sau)")
            }
        } else {
            lines.append("   Kệ file: chưa có")
        }
        let settings = AppSettings.shared
        let flags: [(String, Bool)] = [("Nhạc", settings.musicEnabled), ("HUD phím", settings.mediaKeysEnabled),
                                       ("⌥Tab", settings.switcherEnabled), ("Spotless", settings.spotlessEnabled),
                                       ("Pin & tai nghe", settings.deviceAlertsEnabled),
                                       ("Tải xong file", settings.downloadsEnabled),
                                       ("Camera & micro", settings.privacyEnabled), ("Chụp & quay", settings.captureEnabled),
                                       ("Ổ cắm ngoài", settings.drivesEnabled),
                                       ("HUD theo màn", settings.hudFollowsMouse), ("Đảo theo màn", settings.islandFollowsMouse),
                                       ("Độ sáng từng màn", settings.brightnessPerScreen),
                                       ("Mọi màn ngoài", settings.allExternalDisplays),
                                       ("⌥Tab màn này", settings.switcherThisScreen),
                                       ("⌥Tab đẩy màn", settings.switcherMoveKey)]
        lines.append("   Đang bật: " + flags.filter { $0.1 }.map { $0.0 }.joined(separator: ", "))
        let off = flags.filter { !$0.1 }.map { $0.0 }
        if !off.isEmpty {
            lines.append("   Đang tắt: " + off.joined(separator: ", "))
        }
    }

    private static func checkLogic() {
        section("Kiểm tra logic")
        expect(DDCMatch.eisa("DEL") == 0x10AC && DDCMatch.eisa("SAM") == 0x4C2D && DDCMatch.eisa("d3l") == nil,
               "Đổi mã hãng màn hình (DEL, SAM) ra số")
        let cleaned = SpotlessWatcher.displayText("a\nb\tc\u{07}")
        let long = SpotlessWatcher.displayText(String(repeating: "x", count: 400))
        expect(cleaned == "a b c" && long.count == 160 && long.hasSuffix("…"),
               "Làm sạch chữ cảnh báo từ Spotless")
        expect(HUDInfo.volume(level: 0.5, muted: false).rowCount == 1
               && HUDInfo.brightness(builtIn: 0.5, external: 0.3, externalName: nil).rowCount == 2
               && HUDInfo.brightness(builtIn: nil, external: 0.3, externalName: nil).rowCount == 1,
               "Số hàng của HUD")
        if let primary = NSScreen.screens.first {
            expect(primary.cgFrame.origin == .zero, "Đổi toạ độ màn hình chính sang toạ độ cửa sổ")
        }
    }

    // MARK: - Ghi báo cáo

    private static func section(_ title: String) {
        lines.append("")
        lines.append("== \(title) ==")
    }

    private static func report(_ status: Status, _ text: String) {
        switch status {
        case .fail: failures += 1
        case .warn: warnings += 1
        case .pass: break
        }
        lines.append("\(status.rawValue) \(text)")
    }

    private static func expect(_ condition: Bool, _ text: String) {
        report(condition ? .pass : .fail, text)
    }

    private static func write() {
        let text = lines.joined(separator: "\n") + "\n"
        print(text, terminator: "")
        let url = reportURL
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? text.write(to: url, atomically: true, encoding: .utf8)
    }
}
