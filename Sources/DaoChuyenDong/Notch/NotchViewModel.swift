import AppKit
import SwiftUI

enum NotchState: Equatable {
    /// Chỉ còn notch (có thể kèm hai cánh nhỏ khi có Pomodoro / giữ máy thức).
    case closed
    /// Rê chuột vào, hoặc có thông báo: xem nhanh.
    case peek
    /// Bấm vào: mở rộng đầy đủ.
    case open

    var rank: Int {
        switch self {
        case .closed: return 0
        case .peek: return 1
        case .open: return 2
        }
    }
}

/// Các tab của phần mở rộng.
enum OpenTab: CaseIterable {
    case main, shelf, display
    /// Mở bằng nút ⚙︎ ở góc phải, không nằm trong hàng tab.
    case settings

    /// Các tab hiện ở hàng tab bên trái.
    static let pills: [OpenTab] = [.main, .shelf, .display]

    var title: String {
        switch self {
        case .main: return "Chính"
        case .shelf: return "Kệ file"
        case .display: return "Điều khiển"
        case .settings: return "Cài đặt"
        }
    }
}

enum BannerAction: Equatable {
    case openSpotless
    /// File vừa tải xong: bấm vào thông báo thì hiện file trong Finder.
    case revealFile(URL)
    /// Ổ vừa cắm: bấm vào thông báo thì mở ổ trong Finder.
    case openVolume(URL)
}

/// Thông báo ngắn hiện trên notch vài giây (hết giờ Pomodoro, pin yếu, cảnh báo từ Spotless).
struct NotchBanner: Equatable {
    let icon: String
    let tint: Color
    let title: String
    let subtitle: String
    /// Bấm vào thông báo thì làm gì; nil: mở rộng notch.
    var action: BannerAction? = nil
    /// Có file đi kèm (tải xong, ảnh chụp màn hình): hiện file kéo ra được, nút Mở/Chép và Finder.
    var file: URL? = nil
    var fileKind: BannerFileKind = .download
    /// Ảnh nhỏ của file (ảnh chụp màn hình); nil thì dùng biểu tượng của Finder.
    var thumbnail: NSImage? = nil
}

enum BannerFileKind: Equatable {
    case download
    case screenshot
}

@MainActor
final class NotchViewModel: ObservableObject {
    @Published private(set) var state: NotchState = .closed
    @Published var geometry: NotchGeometry
    @Published private(set) var banner: NotchBanner?
    /// Ổ ngoài đang gắn (ô Máy hiện tốc độ của ổ cắm sau cùng).
    @Published private(set) var drives: [DriveWatcher.Drive] = []
    @Published private(set) var tab: OpenTab = .main
    /// Đang có file được kéo ngang qua notch.
    @Published private(set) var dropTargeted = false
    /// HUD âm lượng / độ sáng đang hiện.
    @Published private(set) var hud: HUDInfo?
    /// Thông báo thiết bị ở hai cánh (cắm sạc, tai nghe), tự thu lại sau vài giây.
    @Published private(set) var activity: IslandActivity?
    /// Màn đặt island đang ở Space toàn màn hình.
    @Published private(set) var fullscreen = false
    private var activityTask: Task<Void, Never>?

    /// Sức khỏe máy: chỉ đo khi island đang mở.
    let health = MacHealthMonitor()
    let pomodoro = PomodoroTimer()
    let keepAwake = KeepAwake()
    let shelf = FileShelf()
    let display = DisplayCenter()
    let sound = SoundCenter()
    let music = NowPlayingMonitor()
    let privacy = PrivacyMonitor()
    let recording = ScreenRecordingWatcher()

    /// Gọi SAU khi trạng thái đổi (controller cập nhật vùng nhận chuột).
    var onStateChanged: ((NotchState) -> Void)?

    /// Chiều rộng mỗi cánh khi thu gọn: đủ cho một con số, không che menu. To theo Cài đặt → Kích cỡ.
    static var wingWidth: CGFloat { sc(62) }

    private var pending: Task<Void, Never>?
    private var hovering = false
    /// Đang kéo một file từ kệ ra ngoài: không thu notch lại giữa chừng.
    private var draggingOut = false

    /// Thời gian chờ trước khi mở xem nhanh (tránh mở nhầm khi chuột lướt qua).
    private let hoverDelay = 0.08
    /// Thời gian chờ trước khi thu lại sau khi chuột rời đi.
    private let leaveDelay = 0.3

    init(geometry: NotchGeometry) {
        self.geometry = geometry
        pomodoro.onFinish = { [weak self] finished, next in
            self?.pomodoroFinished(finished, next: next)
        }
        keepAwake.onLowBattery = { [weak self] in
            self?.showBanner(NotchBanner(icon: "cup.and.saucer.fill", tint: .yellow,
                                         title: "Đã tắt giữ máy thức",
                                         subtitle: "Pin dưới 20% và chưa cắm sạc"))
        }
    }

    /// Có hoạt động cần hiện ở hai cánh khi thu gọn.
    var hasCompactActivity: Bool {
        activity != nil || pomodoro.isActive || keepAwake.isActive || music.showsCompact
            || privacy.isActive || recording.isRecording
    }

    // MARK: - Kích thước theo trạng thái

    /// Kích thước phần thân đen, chưa tính hai vai.
    /// Mọi phần ngoài notch thật đều nhân theo Cài đặt → Kích cỡ (sc), notch thật giữ nguyên cỡ máy.
    func bodySize(for state: NotchState) -> CGSize {
        let n = geometry.notchSize
        switch state {
        case .closed:
            if let activity {
                return CGSize(width: n.width + sc(activity.wingWidth) * 2, height: n.height)
            }
            return hasCompactActivity ? CGSize(width: n.width + Self.wingWidth * 2, height: n.height) : n
        case .peek:
            if let hud {
                // HUD gọn: rộng bằng notch cộng hai cánh, chỉ nhô xuống dưới notch một dải mỏng.
                let extra: CGFloat = hud.rowCount > 1 ? Self.hudTwoRowExtra : Self.hudOneRowExtra
                return CGSize(width: n.width + Self.wingWidth * 2, height: n.height + sc(extra))
            }
            if banner == nil, recording.isRecording {
                // Đang quay màn hình: hàng thời gian + nút Dừng, cỡ như thông báo.
                return CGSize(width: max(n.width + sc(250), sc(440)), height: n.height + sc(52))
            }
            if banner == nil, music.track != nil {
                // Nhạc: bìa đĩa, tên bài và ba nút điều khiển.
                return CGSize(width: max(n.width + sc(250), sc(440)), height: n.height + sc(Self.musicPeekExtra))
            }
            return CGSize(width: max(n.width + sc(250), sc(440)), height: n.height + sc(52))
        case .open:
            // Notch ảo trên màn ngoài thấp hơn notch MacBook: tính như notch 32 điểm để các ô bên trong
            // không bị ép thấp đi trên màn ngoài.
            var height = max(n.height, Self.minOpenNotch) + Self.openBaseHeight
            if tab == .settings {
                // Trang Cài đặt có nhiều dòng bật/tắt hơn: cao hơn một chút.
                height += Self.settingsExtra
            }
            if tab == .main {
                // Hàng ô ở tab Chính gọn hơn các tab khác; có nhạc thì thêm mục Đang phát.
                height -= Self.mainTileTrim
                if music.track != nil {
                    height += Self.musicSectionHeight
                }
            }
            return CGSize(width: max(n.width + sc(510), sc(700)), height: sc(height))
        }
    }

    /// Chiều cao mở rộng của tab Kệ file / Điều khiển (chưa tính notch).
    static let openBaseHeight: CGFloat = 196
    /// Phần mở rộng tính notch tối thiểu chừng này (notch MacBook Air M2 ~32 điểm).
    static let minOpenNotch: CGFloat = 32
    /// Tab Chính thấp hơn chừng này: hàng ô còn khoảng 120 điểm thay vì 160.
    static let mainTileTrim: CGFloat = 40
    /// Trang Cài đặt cao hơn chừng này (cột Chung có 4 dòng + nút Thoát).
    static let settingsExtra: CGFloat = 8

    /// Phần nhô xuống khi rê chuột lúc đang có nhạc.
    static let musicPeekExtra: CGFloat = 54
    /// Mục Đang phát ở tab Chính (cao 54 + khoảng cách 12).
    static let musicSectionHeight: CGFloat = 66

    /// Phần HUD nhô xuống dưới notch: một hàng / hai hàng.
    static let hudOneRowExtra: CGFloat = 28
    static let hudTwoRowExtra: CGFloat = 50

    func topRadius(for state: NotchState) -> CGFloat {
        let radius: CGFloat
        switch state {
        case .closed: radius = 6
        case .peek: radius = hud == nil ? 14 : 10
        case .open: radius = 14
        }
        return radiusScaled(radius, state)
    }

    func bottomRadius(for state: NotchState) -> CGFloat {
        let radius: CGFloat
        switch state {
        case .closed: radius = 10
        case .peek: radius = hud == nil ? 22 : 16
        case .open: radius = 34
        }
        return radiusScaled(radius, state)
    }

    /// Bo góc to theo Kích cỡ, trừ lúc thu gọn trên notch thật (phải khớp đúng góc notch của máy).
    private func radiusScaled(_ radius: CGFloat, _ state: NotchState) -> CGFloat {
        state == .closed && geometry.hasNotch ? radius : sc(radius)
    }

    /// Cửa sổ giữ cố định ở kích thước lớn nhất (cộng chỗ cho hiệu ứng lò xo vượt đà),
    /// để không phải đổi khung cửa sổ trong lúc hiệu ứng chạy.
    var windowSize: CGSize {
        let n = geometry.notchSize
        let width = max(n.width + 510, 700)
        // Cửa sổ cố định theo trường hợp cao nhất (tab nào, có nhạc hay không, cỡ lớn nhất),
        // để không phải đổi kích thước cửa sổ.
        let tallest = max(Self.openBaseHeight + Self.settingsExtra,
                          Self.openBaseHeight - Self.mainTileTrim + Self.musicSectionHeight)
        let scale = CGFloat(AppSettings.maxScale)
        return CGSize(width: (width + 14 * 2) * scale + 60,
                      height: (max(n.height, Self.minOpenNotch) + tallest) * scale + 30)
    }

    /// Vùng nhận chuột của island ở trạng thái đang có, theo toạ độ màn hình.
    /// bodySize đã tính theo Kích cỡ nên vùng này to theo luôn.
    func hotZone(for state: NotchState) -> CGRect {
        // Ẩn lúc toàn màn hình trên màn ngoài: rê chuột lên mép trên video không mở island.
        if state == .closed && hidesWhenClosed {
            return .null
        }
        let size = bodySize(for: state)
        let pad: CGFloat = state == .closed ? 2 : 6
        return CGRect(x: geometry.centerX - size.width / 2 - pad,
                      y: geometry.topY - size.height - pad,
                      width: size.width + pad * 2,
                      height: size.height + pad + 2)
    }

    /// Toàn màn hình trên màn không có notch thật: island thu gọn ẩn đi (không có dải đen quanh notch như MacBook
    /// để nằm lên, hiện ra sẽ che video). HUD, thông báo vẫn hiện như thường.
    var hidesWhenClosed: Bool {
        fullscreen && !geometry.hasNotch
    }

    func setFullscreen(_ value: Bool) {
        guard fullscreen != value else { return }
        fullscreen = value
    }

    // MARK: - Chuột

    func mouseEntered() {
        hovering = true
        pending?.cancel()
        guard state == .closed else { return }
        schedule(after: hoverDelay) { [weak self] in
            guard let self, self.hovering else { return }
            self.set(.peek)
        }
    }

    func mouseExited() {
        hovering = false
        guard !draggingOut else { return }
        scheduleClose(after: leaveDelay)
    }

    /// Bấm vào island: thông báo có hành động riêng thì làm việc đó, còn lại thì mở rộng.
    func tapped() {
        pending?.cancel()
        if state == .peek, let action = banner?.action {
            perform(action)
            set(.closed)
            return
        }
        if state != .open {
            set(.open)
        }
    }

    func select(_ tab: OpenTab) {
        // Tab Chính thấp hơn các tab khác: đổi tab thì khung co giãn mềm theo.
        withAnimation(.spring(response: 0.32, dampingFraction: 0.9)) {
            self.tab = tab
        }
    }

    /// Thu lại ngay, không hiệu ứng (khi vào toàn màn hình, đổi màn hình…).
    func forceClose() {
        pending?.cancel()
        hovering = false
        draggingOut = false
        set(.closed, animated: false)
    }

    // MARK: - Kéo thả

    /// File được kéo vào notch: mở rộng ngay ở tab Kệ file để có chỗ thả rộng.
    func setDropTargeted(_ targeted: Bool) {
        dropTargeted = targeted
        guard targeted else { return }
        pending?.cancel()
        hovering = true
        tab = .shelf
        if state != .open {
            set(.open)
        }
    }

    func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        var accepted = false
        for provider in providers where provider.canLoadObject(ofClass: URL.self) {
            accepted = true
            _ = provider.loadObject(ofClass: URL.self) { [weak self] url, _ in
                guard let url else { return }
                Task { @MainActor in
                    self?.shelf.add([url])
                }
            }
        }
        dropTargeted = false
        return accepted
    }

    func beginDragOut() {
        draggingOut = true
        pending?.cancel()
    }

    /// Nhả chuột sau khi kéo file ra: nếu chuột đã ra ngoài thì thu notch lại.
    func endDragOut() {
        guard draggingOut else { return }
        draggingOut = false
        if !hovering {
            scheduleClose(after: leaveDelay)
        }
    }

    // MARK: - HUD

    /// Cắm sạc / tai nghe: hai cánh dài ra, hiện vài giây rồi thu lại.
    /// Đang rê chuột hay mở notch thì thôi, không chen vào.
    func showActivity(_ activity: IslandActivity) {
        guard state == .closed else { return }
        activityTask?.cancel()
        withAnimation(.spring(response: 0.42, dampingFraction: 0.78)) {
            self.activity = activity
        }
        let duration = activity.duration
        activityTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(duration * 1_000_000_000))
            guard !Task.isCancelled, let self else { return }
            withAnimation(.spring(response: 0.34, dampingFraction: 0.9)) {
                self.activity = nil
            }
        }
    }

    /// Pin tai nghe đến sau lúc kết nối: cập nhật nếu thông báo của đúng tai nghe đó còn đang hiện.
    func updateHeadphoneBattery(name: String, battery: HeadphoneBattery) {
        guard case let .headphones(shownName, icon, _) = activity, shownName == name else { return }
        withAnimation(.easeOut(duration: 0.2)) {
            activity = .headphones(name: name, icon: icon, battery: battery)
        }
    }

    /// Hiện thanh âm lượng / độ sáng dưới notch; tự thu lại sau 1,4 giây.
    func showHUD(_ info: HUDInfo) {
        // Đang hiện thông báo/chỉ số mà chuyển sang HUD (hoặc đổi số hàng) thì co giãn mềm, không giật.
        if state == .peek, hud?.rowCount != info.rowCount {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.92)) {
                hud = info
            }
        } else {
            hud = info
        }
        if state == .closed {
            set(.peek)
        }
        guard !hovering else { return }
        scheduleClose(after: 1.4)
    }

    // MARK: - Thông báo

    /// Nở notch ra hiện thông báo; tự thu lại sau vài giây nếu người dùng không rê chuột vào.
    func showBanner(_ banner: NotchBanner, duration: Double = 5) {
        self.banner = banner
        if state == .closed {
            set(.peek)
        }
        guard !hovering else { return }
        scheduleClose(after: duration)
    }

    /// Cảnh báo từ Spotless Mac (đọc từ watch.jsonl). Bấm vào thì mở Spotless.
    func showSpotlessEvent(kind: String, text: String) {
        let style = Self.spotlessStyle(for: kind)
        showBanner(NotchBanner(icon: style.icon, tint: style.tint, title: style.title,
                               subtitle: text, action: .openSpotless),
                   duration: 8)
    }

    private static func spotlessStyle(for kind: String) -> (icon: String, tint: Color, title: String) {
        switch kind {
        case "stuck": return ("exclamationmark.triangle.fill", .yellow, "Tiến trình bị kẹt")
        case "kill": return ("xmark.octagon.fill", .orange, "Đã buộc dừng tiến trình kẹt")
        case "battery": return ("battery.25", .yellow, "Pin tụt dù đang cắm sạc")
        case "slow": return ("bolt.fill", .yellow, "Sạc chậm")
        case "heat": return ("thermometer.sun.fill", .orange, "Máy đang nóng")
        case "disk": return ("internaldrive.fill", .orange, "Ổ trong sắp đầy")
        case "pressure": return ("memorychip.fill", .red, "Máy thiếu RAM")
        default: return ("info.circle.fill", .blue, "Spotless Mac")
        }
    }

    private func perform(_ action: BannerAction) {
        switch action {
        case .openSpotless:
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "local.donmac.app") {
                NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
            }
        case let .revealFile(url):
            NSWorkspace.shared.activateFileViewerSelecting([url])
        case let .openVolume(url):
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - Ổ cắm ngoài

    /// Cắm ổ: tên, chuẩn kết nối thật, dung lượng trống. SSD mà chỉ chạy USB 2.0 thì nhắc đổi cáp hay cổng.
    func showDriveMounted(_ drive: DriveWatcher.Drive) {
        var parts: [String] = []
        if let label = drive.connection.label {
            parts.append(label)
        }
        if let free = drive.freeBytes, let total = drive.totalBytes, total > 0 {
            let format = ByteCountFormatter()
            format.countStyle = .file
            parts.append("trống \(format.string(fromByteCount: free)) / \(format.string(fromByteCount: total))")
        }
        if drive.isSlowerThanItCouldBe {
            showBanner(NotchBanner(icon: "externaldrive.badge.exclamationmark", tint: .orange,
                                   title: "\(drive.name) đang chạy chậm",
                                   subtitle: (drive.connection.label ?? "USB 2.0") + ": thử cáp hoặc cổng USB-C khác",
                                   action: .openVolume(drive.url)),
                       duration: 7)
            return
        }
        showBanner(NotchBanner(icon: "externaldrive.fill.badge.checkmark", tint: .green,
                               title: "Đã nhận \(drive.name)",
                               subtitle: parts.isEmpty ? "Đã gắn ổ" : parts.joined(separator: " · "),
                               action: .openVolume(drive.url)),
                   duration: 5)
    }

    func updateDrives(_ list: [DriveWatcher.Drive]) {
        drives = list
    }

    func showDriveUnmounted(_ name: String) {
        showBanner(NotchBanner(icon: "eject.fill", tint: Color(white: 0.75),
                               title: "Đã tháo \(name)", subtitle: "Ổ không còn gắn vào máy"),
                   duration: 3)
    }

    // MARK: - Tải xong file, pin yếu

    /// File vừa tải xong trong ~/Downloads: thông báo có tên file, dung lượng; kéo biểu tượng ra app khác được.
    func showDownloadFinished(_ url: URL, others: Int) {
        var subtitle = "Đã tải xong"
        if let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize {
            subtitle += " · " + ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file)
        }
        if others > 0 {
            subtitle += " · và \(others) file khác"
        }
        showBanner(NotchBanner(icon: "arrow.down.circle.fill", tint: .blue,
                               title: url.lastPathComponent, subtitle: subtitle,
                               action: .revealFile(url), file: url),
                   duration: 5)
    }

    /// Vừa chụp / quay màn hình xong: ảnh nhỏ kéo thẳng vào app khác được, nút Chép (ảnh) hoặc Mở (video).
    func showScreenCapture(_ url: URL) {
        let movie = ScreenCaptureFiles.isMovie(url)
        var subtitle = movie ? "Bản ghi màn hình" : "Kéo ảnh vào app khác hoặc bấm Chép"
        if movie, let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize {
            subtitle += " · " + ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file)
        }
        showBanner(NotchBanner(icon: movie ? "video.fill" : "camera.viewfinder", tint: .white,
                               title: movie ? "Đã quay màn hình" : "Đã chụp màn hình",
                               subtitle: subtitle,
                               action: .revealFile(url), file: url, fileKind: .screenshot,
                               thumbnail: movie ? nil : ScreenCaptureFiles.thumbnail(of: url)),
                   duration: 5)
    }

    /// Camera / micro vừa bật: hai cánh báo kèm tên app; sau đó chỉ còn chấm nhỏ ở cánh phải.
    func showPrivacyStarted(camera: Bool, app: String?) {
        showActivity(.privacy(camera: camera, app: app))
    }

    /// Pin yếu: notch đang thu gọn thì hai cánh đỏ; đang rê chuột / mở thì dùng thông báo để không bị bỏ lỡ.
    func showLowBattery(percent: Int) {
        if state == .closed {
            showActivity(.lowBattery(percent: percent))
        } else {
            showBanner(NotchBanner(icon: "battery.25", tint: .red,
                                   title: "Pin yếu: còn \(percent)%",
                                   subtitle: "Cắm sạc sớm để không bị tắt máy"))
        }
    }

    private func pomodoroFinished(_ finished: PomodoroTimer.Phase, next: PomodoroTimer.Phase) {
        let minutes = Int(pomodoro.duration(of: next) / 60)
        if finished == .focus {
            showBanner(NotchBanner(icon: "cup.and.saucer.fill", tint: .orange,
                                   title: "Hết giờ tập trung",
                                   subtitle: "Bấm vào đây để nghỉ \(minutes) phút"))
        } else {
            showBanner(NotchBanner(icon: "timer", tint: .orange,
                                   title: "Hết giờ nghỉ",
                                   subtitle: "Bấm vào đây để tập trung \(minutes) phút"))
        }
    }

    // MARK: - Nội bộ

    private func scheduleClose(after seconds: Double) {
        schedule(after: seconds) { [weak self] in
            guard let self, !self.hovering, !self.draggingOut else { return }
            self.set(.closed)
        }
    }

    private func schedule(after seconds: Double, _ action: @escaping @MainActor () -> Void) {
        pending?.cancel()
        pending = Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            if Task.isCancelled { return }
            action()
        }
    }

    private func set(_ newState: NotchState, animated: Bool = true) {
        guard newState != state else { return }
        // Rê chuột vào lúc đang có thông báo thiết bị: bỏ thông báo, mở như thường.
        if newState != .closed, activity != nil {
            activityTask?.cancel()
            activity = nil
        }
        if animated {
            // Nở ra: lò xo hơi nảy như Dynamic Island. Thu lại: nhanh, gọn, không nảy.
            let growing = newState.rank > state.rank
            let animation: Animation = growing
                ? .spring(response: 0.42, dampingFraction: 0.76)
                : .spring(response: 0.3, dampingFraction: 0.92)
            withAnimation(animation) {
                state = newState
            }
        } else {
            state = newState
        }

        if newState == .closed {
            health.stop()
            dropTargeted = false
            // Xoá thông báo sau khi hiệu ứng thu lại chạy xong.
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 350_000_000)
                guard let self, self.state == .closed else { return }
                self.banner = nil
                self.hud = nil
                // Lần mở sau về lại tab Chính thay vì kẹt ở Cài đặt.
                if self.tab == .settings {
                    self.tab = .main
                }
            }
        } else if newState == .open
                    || (banner == nil && hud == nil && music.track == nil && !recording.isRecording) {
            health.start()
        }
        onStateChanged?(newState)
    }
}
