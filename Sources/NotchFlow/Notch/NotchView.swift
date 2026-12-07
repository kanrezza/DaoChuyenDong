import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Toàn bộ nội dung vẽ trong cửa sổ notch.
/// Chỉ khung đen (và hình cắt) đổi kích thước theo hiệu ứng; nội dung bên trong luôn dàn trang
/// ở kích thước cuối cùng nên không phải tính lại ở mỗi khung hình → mượt hơn.
struct NotchView: View {
    @ObservedObject var model: NotchViewModel
    @ObservedObject var pomodoro: PomodoroTimer
    @ObservedObject var keepAwake: KeepAwake
    @ObservedObject var music: NowPlayingMonitor
    @ObservedObject var privacy: PrivacyMonitor
    @ObservedObject var recording: ScreenRecordingWatcher

    var body: some View {
        let state = model.state
        let size = model.bodySize(for: state)
        let shoulder = model.topRadius(for: state)
        let shape = NotchShape(topRadius: shoulder, bottomRadius: model.bottomRadius(for: state))
        let hasWings = model.hasCompactActivity
        let hasTrack = music.track != nil
        // Màn ngoài không có notch thật: lúc thu gọn mà không có hoạt động thì không vẽ gì cả.
        let visible = state != .closed || model.geometry.hasNotch || hasWings

        ZStack(alignment: .top) {
            Color.black
            NotchContent(state: state, model: model, music: music, privacy: privacy, recording: recording,
                         hasWings: hasWings)
        }
        .frame(width: size.width + shoulder * 2, height: size.height, alignment: .top)
        .clipShape(shape)
        // Hai cánh mọc ra / thu vào khi bật hoặc tắt Pomodoro, giữ máy thức, khi nhạc phát/dừng.
        .animation(.spring(response: 0.4, dampingFraction: 0.8), value: hasWings)
        // Nhạc bắt đầu/kết thúc lúc notch đang mở: co giãn mềm thay vì nhảy kích thước.
        .animation(.spring(response: 0.36, dampingFraction: 0.86), value: hasTrack)
        .opacity(visible ? 1 : 0)
        .contentShape(shape)
        .onTapGesture { model.tapped() }
        // Kéo file vào notch: mở tab Kệ file để thả.
        .onDrop(of: [UTType.fileURL],
                isTargeted: Binding(get: { model.dropTargeted }, set: { model.setDropTargeted($0) })) { providers in
            model.handleDrop(providers)
        }
        .contextMenu {
            Button(pomodoro.isRunning ? "Tạm dừng Pomodoro" : "Bắt đầu Pomodoro") { pomodoro.toggle() }
            Button(keepAwake.isActive ? "Tắt giữ máy thức" : "Giữ máy thức (\(keepAwake.option.label))") {
                keepAwake.toggle()
            }
            Divider()
            if LaunchAtLogin.isInstalled {
                Toggle("Mở cùng macOS", isOn: Binding(
                    get: { LaunchAtLogin.isEnabled },
                    set: { LaunchAtLogin.set($0) }
                ))
            }
            Button("Thu gọn") { model.forceClose() }
            Button("Thoát NotchFlow") { NSApp.terminate(nil) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .environment(\.locale, Locale(identifier: "vi_VN"))
        .preferredColorScheme(.dark)
    }
}

/// Nội dung theo từng trạng thái, mỗi trạng thái có kích thước cố định của riêng nó.
struct NotchContent: View {
    let state: NotchState
    // Phải quan sát model: nếu chỉ giữ tham chiếu thường, SwiftUI thấy state/hasWings không đổi
    // nên bỏ qua vẽ lại → HUD đứng yên ở số cũ khi bấm phím liên tục.
    @ObservedObject var model: NotchViewModel
    @ObservedObject var music: NowPlayingMonitor
    @ObservedObject var privacy: PrivacyMonitor
    @ObservedObject var recording: ScreenRecordingWatcher
    let hasWings: Bool

    /// Hiện ra: mờ dần vào và hơi phóng từ trên xuống, trễ một chút sau khi khung bắt đầu nở.
    /// Biến mất: tắt rất nhanh để khung thu lại gọn.
    private var appear: AnyTransition {
        .asymmetric(
            insertion: .opacity.combined(with: .scale(scale: 0.94, anchor: .top))
                .animation(.easeOut(duration: 0.22).delay(0.06)),
            removal: .opacity.animation(.easeIn(duration: 0.08))
        )
    }

    var body: some View {
        let notchSize = model.geometry.notchSize
        switch state {
        case .closed:
            if let activity = model.activity {
                let closedSize = model.bodySize(for: .closed)
                ActivityWings(activity: activity, notchSize: notchSize)
                    .frame(width: closedSize.width, height: closedSize.height)
                    .transition(.opacity)
            } else if hasWings {
                let closedSize = model.bodySize(for: .closed)
                CompactWings(pomodoro: model.pomodoro, keepAwake: model.keepAwake, music: music,
                             privacy: privacy, recording: recording, notchSize: notchSize)
                    .frame(width: closedSize.width, height: closedSize.height)
                    .transition(.opacity)
            } else {
                Color.clear
                    .frame(width: 1, height: 1)
            }
        case .peek:
            let peekSize = model.bodySize(for: .peek)
            Group {
                if let hud = model.hud {
                    HUDView(info: hud)
                        .padding(.top, notchSize.height + 6)
                        .padding(.horizontal, 16)
                } else {
                    Group {
                        if let banner = model.banner {
                            BannerRow(banner: banner, onDragStart: { model.beginDragOut() })
                        } else if recording.isRecording {
                            RecordingPeekRow(recording: recording)
                        } else if music.track != nil {
                            MusicPeekRow(music: music)
                                .padding(.top, 2)
                        } else {
                            HealthPeekRow(health: model.health)
                        }
                    }
                    .padding(.top, notchSize.height + 4)
                    .padding(.horizontal, 18)
                }
            }
            .frame(width: peekSize.width, height: peekSize.height, alignment: .top)
            .transition(appear)
        case .open:
            let openSize = model.bodySize(for: .open)
            OpenView(model: model, notchWidth: notchSize.width)
                .padding(.top, 8)
                .padding(.horizontal, 22)
                .padding(.bottom, 18)
                .frame(width: openSize.width, height: openSize.height, alignment: .top)
                .transition(appear)
        }
    }
}

// MARK: - Thu gọn: hai cánh hai bên camera

struct CompactWings: View {
    @ObservedObject var pomodoro: PomodoroTimer
    @ObservedObject var keepAwake: KeepAwake
    @ObservedObject var music: NowPlayingMonitor
    @ObservedObject var privacy: PrivacyMonitor
    @ObservedObject var recording: ScreenRecordingWatcher
    let notchSize: CGSize

    var body: some View {
        let showsMusic = music.showsCompact && music.track != nil
        HStack(spacing: 0) {
            // Cánh trái: đang quay màn hình (ưu tiên), hoặc bìa đĩa (có nhạc), Pomodoro.
            HStack(spacing: 6) {
                if let startedAt = recording.startedAt {
                    RecordingWing(startedAt: startedAt)
                } else if showsMusic {
                    ArtworkView(image: music.artwork, accent: music.accent, size: 20, radius: 5)
                    if pomodoro.isActive {
                        // Đang có nhạc thì Pomodoro chỉ còn vòng nhỏ cho đủ chỗ.
                        TimelineView(.periodic(from: .now, by: 15)) { context in
                            MiniRing(fraction: pomodoro.progress(at: context.date))
                        }
                        .frame(width: 13, height: 13)
                        .opacity(pomodoro.isPaused ? 0.6 : 1)
                    }
                } else if pomodoro.isActive {
                    PomodoroCompact(pomodoro: pomodoro)
                }
            }
            .padding(.leading, 8)
            .frame(width: NotchViewModel.wingWidth, alignment: .leading)
            // Vùng camera: để trống.
            Color.clear
                .frame(width: notchSize.width)
            // Cánh phải: giữ máy thức, sóng nhạc, đèn camera/micro (sát mép ngoài như iPhone).
            HStack(spacing: 7) {
                if keepAwake.isActive {
                    KeepAwakeCompact()
                }
                if showsMusic {
                    WaveformView(playing: music.track?.isPlaying == true, color: music.accent)
                        .frame(width: 16, height: 12)
                }
                if privacy.isActive {
                    PrivacyDot(camera: privacy.cameraOn)
                }
            }
            .padding(.trailing, 10)
            .frame(width: NotchViewModel.wingWidth, alignment: .trailing)
        }
        .frame(height: notchSize.height)
    }
}

// MARK: - Thông báo

struct BannerRow: View {
    let banner: NotchBanner
    /// Bắt đầu kéo file ra khỏi notch (giữ notch mở trong lúc kéo).
    var onDragStart: () -> Void = {}

    var body: some View {
        if let file = banner.file {
            FileBannerRow(banner: banner, file: file, onDragStart: onDragStart)
        } else {
            plainRow
        }
    }

    private var plainRow: some View {
        HStack(spacing: 10) {
            Image(systemName: banner.icon)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.black)
                .frame(width: 32, height: 32)
                .background(Circle().fill(banner.tint))
            VStack(alignment: .leading, spacing: 1) {
                Text(banner.title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                Text(banner.subtitle)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            if banner.action == .openSpotless {
                Image(systemName: "arrow.up.forward.app")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(height: 40)
    }
}

/// Thông báo tải xong: biểu tượng thật của file (kéo thẳng vào app khác được), tên, dung lượng,
/// nút Mở và nút hiện trong Finder. Bấm vào phần còn lại cũng là hiện trong Finder.
struct FileBannerRow: View {
    let banner: NotchBanner
    let file: URL
    let onDragStart: () -> Void
    @State private var copied = false

    var body: some View {
        HStack(spacing: 10) {
            preview
                .onDrag {
                    onDragStart()
                    return NSItemProvider(contentsOf: file) ?? NSItemProvider()
                }
                .help("Kéo vào app khác")
            VStack(alignment: .leading, spacing: 1) {
                Text(banner.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .truncationMode(.middle)
                Text(banner.subtitle)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color(white: 0.55))
            }
            .lineLimit(1)
            Spacer(minLength: 6)
            if banner.fileKind == .screenshot, !ScreenCaptureFiles.isMovie(file) {
                // Ảnh chụp: chép vào clipboard để dán thẳng vào chat.
                TilePrimaryButton(icon: copied ? "checkmark" : nil, title: copied ? "Đã chép" : "Chép",
                                  fill: Color(white: 0.2), foreground: .white) {
                    ScreenCaptureFiles.copyToClipboard(file)
                    copied = true
                }
            } else {
                TilePrimaryButton(title: "Mở", fill: Color(white: 0.2), foreground: .white) {
                    NSWorkspace.shared.open(file)
                }
            }
            Button {
                NSWorkspace.shared.activateFileViewerSelecting([file])
            } label: {
                Image(systemName: "folder")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(Color(white: 0.2)))
                    .contentShape(Circle())
            }
            .buttonStyle(PressableButtonStyle())
            .help("Hiện trong Finder")
        }
        .frame(height: 40)
    }

    /// Ảnh chụp màn hình: ảnh nhỏ thật, bo góc có viền mảnh. File khác: biểu tượng của Finder.
    @ViewBuilder private var preview: some View {
        if let thumbnail = banner.thumbnail {
            Image(nsImage: thumbnail)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fill)
                .frame(width: 44, height: 34)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(Color.white.opacity(0.18), lineWidth: 1))
        } else {
            Image(nsImage: NSWorkspace.shared.icon(forFile: file.path))
                .resizable()
                .interpolation(.high)
                .frame(width: 34, height: 34)
        }
    }
}

// MARK: - Mở rộng

struct OpenView: View {
    @ObservedObject var model: NotchViewModel
    @ObservedObject var shelf: FileShelf
    @ObservedObject var music: NowPlayingMonitor
    let notchWidth: CGFloat

    init(model: NotchViewModel, notchWidth: CGFloat) {
        _model = ObservedObject(wrappedValue: model)
        _shelf = ObservedObject(wrappedValue: model.shelf)
        _music = ObservedObject(wrappedValue: model.music)
        self.notchWidth = notchWidth
    }

    var body: some View {
        VStack(spacing: 14) {
            // Hàng trên cùng nằm hai bên camera: tab bên trái; ngày và cài đặt bên phải.
            HStack(spacing: 0) {
                TabPills(selected: model.tab, shelfCount: shelf.items.count) { model.select($0) }
                Spacer(minLength: notchWidth + 24)
                TimelineView(.everyMinute) { context in
                    Text(context.date, format: .dateTime.weekday(.wide).day().month(.defaultDigits))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .padding(.trailing, 10)
                // Cài đặt: bấm để mở, bấm lần nữa để quay về tab Chính.
                Button {
                    model.select(model.tab == .settings ? .main : .settings)
                } label: {
                    let active = model.tab == .settings
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(active ? Color.white : Color(white: 0.56))
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(Color(white: active ? 0.23 : 0.12)))
                        .contentShape(Circle())
                }
                .buttonStyle(PressableButtonStyle())
                .help("Cài đặt NotchFlow")
                .accessibilityLabel("Cài đặt")
            }
            .frame(height: 28)

            switch model.tab {
            case .main:
                VStack(spacing: 12) {
                    if music.track != nil {
                        NowPlayingSection(music: music)
                            .transition(.opacity)
                    }
                    HStack(spacing: 10) {
                        MachineTile(health: model.health)
                            .frame(width: 190)
                        PomodoroTile(pomodoro: model.pomodoro)
                        BatteryTile(health: model.health)
                        KeepAwakeTile(keepAwake: model.keepAwake)
                    }
                }
            case .shelf:
                ShelfView(shelf: shelf, targeted: model.dropTargeted) {
                    model.beginDragOut()
                }
            case .display:
                ControlsTabView(display: model.display, sound: model.sound)
            case .settings:
                SettingsView(settings: AppSettings.shared)
            }
        }
        .foregroundStyle(.white)
    }
}

struct TabPills: View {
    let selected: OpenTab
    let shelfCount: Int
    let onSelect: (OpenTab) -> Void

    var body: some View {
        HStack(spacing: 2) {
            ForEach(OpenTab.pills, id: \.self) { tab in
                let isSelected = tab == selected
                Button {
                    onSelect(tab)
                } label: {
                    Text(tab == .shelf && shelfCount > 0 ? "\(tab.title) · \(shelfCount)" : tab.title)
                        .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? Color.white : Color(white: 0.56))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(isSelected ? Color(white: 0.23) : Color.clear))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(Capsule().fill(Color(white: 0.11)))
    }
}

struct ComingSoon: View {
    let icon: String
    let title: String
    let note: String

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(Color(white: 0.6))
            Text(title)
                .font(.system(size: 14, weight: .semibold))
            Text(note)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Color(white: 0.08)))
    }
}

extension View {
    /// Nền chung của các ô trong phần mở rộng.
    func tileBackground() -> some View {
        frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(14)
            .background(RoundedRectangle(cornerRadius: TileStyle.radius, style: .continuous).fill(TileStyle.fill))
    }
}
