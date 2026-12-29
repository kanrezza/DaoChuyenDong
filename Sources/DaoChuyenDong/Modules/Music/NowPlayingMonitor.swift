import AppKit
import Security
import SwiftUI

/// Bài đang phát, theo MediaRemote (Spotify, Apple Music, YouTube trong Brave/Chrome, NCT trên web…).
struct NowPlayingTrack: Equatable {
    var title: String
    var artist: String
    var album: String
    var bundleID: String?
    var duration: Double?
    var elapsed: Double?
    /// Lúc đo `elapsed`; vị trí hiện tại = elapsed + (bây giờ − timestamp) × tốc độ khi đang phát.
    var timestamp: Date
    var rate: Double
    var isPlaying: Bool

    func position(at date: Date) -> Double? {
        guard let elapsed else { return nil }
        var value = elapsed
        if isPlaying {
            value += date.timeIntervalSince(timestamp) * (rate > 0 ? rate : 1)
        }
        if let duration, duration > 0 {
            value = min(value, duration)
        }
        return max(0, value)
    }
}

/// Theo dõi "Đang phát" qua trợ giúp chạy trong /usr/bin/perl (xem Sources/DaoChuyenDongMedia).
/// Trợ giúp chỉ thức dậy khi MediaRemote báo đổi bài/trạng thái, không hỏi vòng.
@MainActor
final class NowPlayingMonitor: ObservableObject {
    @Published private(set) var track: NowPlayingTrack?
    @Published private(set) var artwork: NSImage?
    /// Màu lấy theo bìa đĩa, dùng cho sóng nhạc.
    @Published private(set) var accent = Color(red: 1, green: 0.42, blue: 0.37)
    /// Hiện bìa đĩa + sóng nhạc ở hai cánh notch: đang phát, hoặc vừa tạm dừng chưa lâu.
    @Published private(set) var showsCompact = false

    enum Command: Int {
        case play = 0
        case pause = 1
        case toggle = 2
        case next = 4
        case previous = 5
    }

    static let defaultAccent = Color(red: 1, green: 0.42, blue: 0.37)
    /// Tạm dừng bao lâu thì thu hai cánh lại.
    private static let lingerSeconds: Double = 20

    private var process: Process?
    private var input: FileHandle?
    private var restarts = 0
    private var stopped = false
    private var lingerTask: Task<Void, Never>?
    private var appNames: [String: String] = [:]

    // MARK: - Tiến trình trợ giúp

    func start() {
        guard process == nil else { return }
        guard let library = Bundle.main.privateFrameworksURL?.appendingPathComponent("libDaoChuyenDongMedia.dylib"),
              FileManager.default.fileExists(atPath: library.path) else {
            NSLog("không thấy libDaoChuyenDongMedia.dylib trong app, tắt phần Nhạc (chạy bằng scripts/dev.sh run)")
            return
        }
        // Thư viện này được nạp vào /usr/bin/perl, nên phải chắc nó đúng là bản đã ký cùng app.
        guard Self.appSignatureIsIntact() else {
            NSLog("chữ ký của app không còn nguyên (có file trong app bị sửa), không chạy trợ giúp nhạc")
            return
        }
        stopped = false
        // Ghi vào ống khi trợ giúp đã chết không được làm Đảo Chuyển Động chết theo.
        signal(SIGPIPE, SIG_IGN)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        process.arguments = ["-e", Self.perlScript, library.path]
        // Môi trường sạch: biến như PERL5OPT, PERL5LIB, DYLD_… do chương trình khác đặt không chen được code vào perl.
        process.environment = ["PATH": "/usr/bin:/bin", "LANG": "en_US.UTF-8", "LC_ALL": "en_US.UTF-8"]
        let output = Pipe()
        let input = Pipe()
        let errors = Pipe()
        process.standardOutput = output
        process.standardInput = input
        process.standardError = errors

        let reader = HelperLineReader { [weak self] update in
            Task { @MainActor in
                self?.apply(update)
            }
        }
        output.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                return
            }
            reader.feed(data)
        }
        errors.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                return
            }
            let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty {
                NSLog("nhạc: %@", text)
            }
        }
        process.terminationHandler = { [weak self] finished in
            let status = finished.terminationStatus
            let pid = finished.processIdentifier
            Task { @MainActor in
                self?.helperExited(pid: pid, status: status)
            }
        }

        do {
            try process.run()
        } catch {
            NSLog("không chạy được trợ giúp nhạc: %@", error.localizedDescription)
            return
        }
        self.process = process
        self.input = input.fileHandleForWriting
        NSLog("đã bật theo dõi nhạc (pid %d)", process.processIdentifier)
    }

    /// Tắt hẳn (thoát app hoặc tắt Nhạc trong Cài đặt): dừng tiến trình perl, xoá bài đang hiện.
    func stop() {
        stopped = true
        process?.terminate()
        process = nil
        input = nil
        restarts = 0
        clear()
    }

    private func helperExited(pid: Int32, status: Int32) {
        // Tắt rồi bật lại nhanh trong Cài đặt: tiến trình cũ báo thoát muộn, đừng đụng tới tiến trình mới.
        if let process, process.processIdentifier != pid {
            return
        }
        process = nil
        input = nil
        guard !stopped else { return }
        restarts += 1
        NSLog("trợ giúp nhạc dừng (mã %d), lần %ld", status, restarts)
        guard restarts <= 5 else {
            NSLog("trợ giúp nhạc dừng nhiều lần, tạm tắt phần Nhạc")
            clear()
            return
        }
        let delay = Double(min(30, restarts * restarts * 2))
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard let self, !self.stopped else { return }
            self.start()
        }
    }

    // MARK: - Điều khiển

    func send(_ command: Command) {
        write("cmd \(command.rawValue)\n")
        // Đổi nút phát/dừng ngay, không chờ trợ giúp báo lại.
        guard command == .toggle || command == .play || command == .pause, var track else { return }
        let now = Date()
        track.elapsed = track.position(at: now)
        track.timestamp = now
        switch command {
        case .play: track.isPlaying = true
        case .pause: track.isPlaying = false
        default: track.isPlaying.toggle()
        }
        self.track = track
        updateCompact()
    }

    func seek(to seconds: Double) {
        write("seek \(seconds)\n")
        guard var track else { return }
        track.elapsed = seconds
        track.timestamp = Date()
        self.track = track
    }

    /// Mở app đang phát (Spotify, Brave…).
    func openPlayer() {
        guard let bundleID = track?.bundleID else { return }
        if let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first {
            app.activate(options: [.activateAllWindows])
        } else if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    /// Tên app đang phát, vd "Spotify", "Brave Browser".
    func appName(for bundleID: String?) -> String? {
        guard let bundleID else { return nil }
        if let cached = appNames[bundleID] {
            return cached.isEmpty ? nil : cached
        }
        var name = ""
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            name = FileManager.default.displayName(atPath: url.path)
            if name.hasSuffix(".app") {
                name = String(name.dropLast(4))
            }
        }
        appNames[bundleID] = name
        return name.isEmpty ? nil : name
    }

    private func write(_ text: String) {
        guard let input, let data = text.data(using: .utf8) else { return }
        do {
            try input.write(contentsOf: data)
        } catch {
            NSLog("không gửi được lệnh nhạc: %@", error.localizedDescription)
        }
    }

    // MARK: - Cập nhật

    fileprivate func apply(_ update: HelperUpdate) {
        restarts = 0
        if update.none {
            clear()
            return
        }
        let next = NowPlayingTrack(title: update.title,
                                   artist: update.artist,
                                   album: update.album,
                                   bundleID: update.bundleID,
                                   duration: update.duration,
                                   elapsed: update.elapsed,
                                   timestamp: update.timestamp.map { Date(timeIntervalSince1970: $0) } ?? Date(),
                                   rate: update.rate ?? 1,
                                   isPlaying: update.playing)
        if next != track {
            track = next
        }
        switch update.art {
        case .keep:
            break
        case .clear:
            artwork = nil
            accent = Self.defaultAccent
        case let .data(data):
            if let image = NSImage(data: data) {
                artwork = image
                accent = Self.accent(of: image)
            }
        }
        updateCompact()
    }

    private func clear() {
        lingerTask?.cancel()
        if track != nil { track = nil }
        if artwork != nil { artwork = nil }
        accent = Self.defaultAccent
        if showsCompact { showsCompact = false }
    }

    private func updateCompact() {
        lingerTask?.cancel()
        guard let track else {
            if showsCompact { showsCompact = false }
            return
        }
        if track.isPlaying {
            if !showsCompact { showsCompact = true }
            return
        }
        guard showsCompact else { return }
        lingerTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(Self.lingerSeconds * 1_000_000_000))
            guard !Task.isCancelled, let self, self.track?.isPlaying != true else { return }
            self.showsCompact = false
        }
    }

    /// Màu nổi bật của bìa đĩa: thu nhỏ còn 8×8 rồi lấy trung bình, ưu tiên điểm tươi và sáng.
    private static func accent(of image: NSImage) -> Color {
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return defaultAccent
        }
        let side = 8
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let drawn: Bool = pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(data: buffer.baseAddress,
                                          width: side,
                                          height: side,
                                          bitsPerComponent: 8,
                                          bytesPerRow: side * 4,
                                          space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
                return false
            }
            context.interpolationQuality = .medium
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return defaultAccent }

        var red = 0.0, green = 0.0, blue = 0.0, total = 0.0
        for index in stride(from: 0, to: pixels.count, by: 4) {
            let r = Double(pixels[index]) / 255
            let g = Double(pixels[index + 1]) / 255
            let b = Double(pixels[index + 2]) / 255
            let high = max(r, g, b)
            let low = min(r, g, b)
            let saturation = high > 0 ? (high - low) / high : 0
            let weight = saturation * high + 0.02
            red += r * weight
            green += g * weight
            blue += b * weight
            total += weight
        }
        guard total > 0 else { return defaultAccent }
        let average = NSColor(srgbRed: red / total, green: green / total, blue: blue / total, alpha: 1)
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
        average.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
        // Bìa gần như đen trắng: dùng trắng ngà cho dễ nhìn trên nền đen.
        if saturation < 0.12 {
            return Color(white: 0.88)
        }
        let lifted = NSColor(hue: hue,
                             saturation: min(max(saturation, 0.45), 0.85),
                             brightness: max(brightness, 0.85),
                             alpha: 1)
        return Color(nsColor: lifted)
    }

    /// perl nạp thư viện trợ giúp rồi gọi daochuyendong_media_run (không bao giờ trả về).
    /// Chế độ tự kiểm tra: chạy trợ giúp một lần, đợi dòng trả lời đầu tiên rồi tắt.
    /// Không ghi tên bài hát vào báo cáo, chỉ ghi có đang phát hay không.
    static func selfTestHelper(timeout: TimeInterval) -> (ok: Bool, detail: String) {
        guard let library = Bundle.main.privateFrameworksURL?.appendingPathComponent("libDaoChuyenDongMedia.dylib"),
              FileManager.default.fileExists(atPath: library.path) else {
            return (false, "không thấy libDaoChuyenDongMedia.dylib trong app")
        }
        guard appSignatureIsIntact() else {
            return (false, "chữ ký app không còn nguyên nên không chạy trợ giúp")
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        process.arguments = ["-e", perlScript, library.path]
        process.environment = ["PATH": "/usr/bin:/bin", "LANG": "en_US.UTF-8", "LC_ALL": "en_US.UTF-8"]
        let output = Pipe()
        let errors = Pipe()
        process.standardOutput = output
        process.standardError = errors
        process.standardInput = Pipe()
        do {
            try process.run()
        } catch {
            return (false, "không chạy được /usr/bin/perl: \(error.localizedDescription)")
        }
        final class Box: @unchecked Sendable {
            var text = ""
        }
        let box = Box()
        let done = DispatchSemaphore(value: 0)
        let reader = output.fileHandleForReading
        DispatchQueue.global(qos: .userInitiated).async {
            var data = Data()
            while true {
                let chunk = reader.availableData
                if chunk.isEmpty { break }
                data.append(chunk)
                if data.contains(0x0A) { break }
            }
            box.text = String(decoding: data, as: UTF8.self)
            done.signal()
        }
        let answered = done.wait(timeout: .now() + timeout) == .success
        process.terminate()
        process.waitUntilExit()
        if answered, box.text.contains("\"none\"") {
            return (true, "trợ giúp nhạc trả lời, hiện không có gì đang phát")
        }
        if answered, box.text.contains("\"title\"") {
            return (true, "trợ giúp nhạc trả lời, đang có nhạc phát")
        }
        let message = String(decoding: errors.fileHandleForReading.availableData, as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return (false, message.isEmpty ? "trợ giúp nhạc không trả lời sau \(Int(timeout)) giây" : message)
    }

    /// Chữ ký của cả app (gồm thư viện trợ giúp trong Contents/Frameworks) còn hợp lệ không.
    /// Ai thay hay sửa file trong app thì dấu niêm phong của chữ ký hỏng: không nạp thư viện lạ vào perl.
    static func appSignatureIsIntact() -> Bool {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(Bundle.main.bundleURL as CFURL, [], &code) == errSecSuccess,
              let code else { return false }
        let flags = SecCSFlags(rawValue: UInt32(kSecCSCheckNestedCode))
        return SecStaticCodeCheckValidity(code, flags, nil) == errSecSuccess
    }

    private static let perlScript = """
    use strict;
    use warnings;
    use DynaLoader;
    my $path = shift @ARGV or die "thiếu đường dẫn thư viện\\n";
    my $handle = DynaLoader::dl_load_file($path, 0) or die "không nạp được thư viện: " . (DynaLoader::dl_error() // '') . "\\n";
    my $symbol = DynaLoader::dl_find_symbol($handle, "daochuyendong_media_run") or die "thư viện thiếu daochuyendong_media_run\\n";
    DynaLoader::dl_install_xsub("main::daochuyendong_media_run", $symbol);
    daochuyendong_media_run();
    """
}

// MARK: - Đọc dòng từ trợ giúp (chạy trên hàng đợi của FileHandle, không phải luồng chính)

fileprivate struct HelperUpdate: Sendable {
    enum Artwork: Sendable {
        case keep
        case clear
        case data(Data)
    }

    var none = false
    var title = ""
    var artist = ""
    var album = ""
    var bundleID: String?
    var duration: Double?
    var elapsed: Double?
    var timestamp: Double?
    var rate: Double?
    var playing = false
    var art: Artwork = .keep

    init?(json: Data) {
        guard let object = (try? JSONSerialization.jsonObject(with: json)) as? [String: Any] else {
            return nil
        }
        if (object["none"] as? Bool) == true {
            none = true
            return
        }
        title = object["title"] as? String ?? ""
        artist = object["artist"] as? String ?? ""
        album = object["album"] as? String ?? ""
        bundleID = object["bundle"] as? String
        duration = (object["duration"] as? NSNumber)?.doubleValue
        elapsed = (object["elapsed"] as? NSNumber)?.doubleValue
        timestamp = (object["timestamp"] as? NSNumber)?.doubleValue
        rate = (object["rate"] as? NSNumber)?.doubleValue
        playing = (object["playing"] as? Bool) ?? false
        if let value = object["art"] {
            if value is NSNull {
                art = .clear
            } else if let text = value as? String, let data = Data(base64Encoded: text) {
                art = .data(data)
            }
        }
    }
}

fileprivate final class HelperLineReader: @unchecked Sendable {
    private var buffer = Data()
    private let onUpdate: @Sendable (HelperUpdate) -> Void

    init(onUpdate: @escaping @Sendable (HelperUpdate) -> Void) {
        self.onUpdate = onUpdate
    }

    /// Chỉ được gọi từ một hàng đợi (readabilityHandler của một FileHandle chạy tuần tự).
    func feed(_ data: Data) {
        buffer.append(data)
        while let newline = buffer.firstIndex(of: 0x0A) {
            let line = buffer.subdata(in: buffer.startIndex..<newline)
            buffer.removeSubrange(buffer.startIndex...newline)
            if let update = HelperUpdate(json: line) {
                onUpdate(update)
            }
        }
    }
}
