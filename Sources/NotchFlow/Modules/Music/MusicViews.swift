import AppKit
import QuartzCore
import SwiftUI

// MARK: - Bìa đĩa

struct ArtworkView: View {
    let image: NSImage?
    let accent: Color
    let size: CGFloat
    let radius: CGFloat

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fill)
            } else {
                // Chưa có bìa (hay gặp với nhạc trên web): khối màu + nốt nhạc.
                ZStack {
                    LinearGradient(colors: [accent.opacity(0.85), accent.opacity(0.35)],
                                   startPoint: .topLeading,
                                   endPoint: .bottomTrailing)
                    Image(systemName: "music.note")
                        .font(.system(size: size * 0.42, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.9))
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .accessibilityLabel("Bìa đĩa")
    }
}

// MARK: - Sóng nhạc

/// Sóng nhạc chạy bằng Core Animation (do WindowServer vẽ), nên app gần như không tốn CPU
/// dù nhạc phát cả ngày. Không phải sóng âm thật: chỉ báo hiệu đang phát.
struct WaveformView: NSViewRepresentable {
    let playing: Bool
    let color: Color
    var bars = 4

    func makeNSView(context: Context) -> WaveformNSView {
        WaveformNSView(bars: bars)
    }

    func updateNSView(_ view: WaveformNSView, context: Context) {
        view.update(playing: playing, color: NSColor(color))
    }
}

final class WaveformNSView: NSView {
    private var barLayers: [CALayer] = []
    private var playing = false
    private static let rest: CGFloat = 0.3
    private static let durations: [CFTimeInterval] = [0.42, 0.55, 0.36, 0.5, 0.46]

    init(bars: Int) {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = false
        for _ in 0..<max(bars, 1) {
            let bar = CALayer()
            bar.backgroundColor = NSColor.white.cgColor
            bar.transform = CATransform3DMakeScale(1, Self.rest, 1)
            layer?.addSublayer(bar)
            barLayers.append(bar)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) không dùng")
    }

    /// Không nhận chuột: bấm vào sóng nhạc vẫn là bấm vào notch.
    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override func layout() {
        super.layout()
        let count = CGFloat(barLayers.count)
        let spacing: CGFloat = 2
        let width = max(1, (bounds.width - spacing * (count - 1)) / count)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (index, bar) in barLayers.enumerated() {
            bar.bounds = CGRect(x: 0, y: 0, width: width, height: bounds.height)
            bar.position = CGPoint(x: CGFloat(index) * (width + spacing) + width / 2, y: bounds.midY)
            bar.cornerRadius = width / 2
        }
        CATransaction.commit()
    }

    func update(playing: Bool, color: NSColor) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for bar in barLayers {
            bar.backgroundColor = color.cgColor
        }
        CATransaction.commit()

        guard playing != self.playing else { return }
        self.playing = playing
        for (index, bar) in barLayers.enumerated() {
            if playing {
                let animation = CABasicAnimation(keyPath: "transform.scale.y")
                animation.fromValue = Self.rest
                animation.toValue = 1.0
                animation.duration = Self.durations[index % Self.durations.count]
                animation.autoreverses = true
                animation.repeatCount = .infinity
                animation.timeOffset = Double(index) * 0.13
                animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                bar.add(animation, forKey: "wave")
            } else {
                bar.removeAnimation(forKey: "wave")
                bar.transform = CATransform3DMakeScale(1, Self.rest, 1)
            }
        }
    }
}

// MARK: - Nút điều khiển

struct PressableButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.86 : 1)
            .opacity(configuration.isPressed ? 0.7 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// Bài trước · phát/dừng · bài tiếp. Nút phụ hơi mờ để nút chính nổi lên.
struct TransportControls: View {
    let music: NowPlayingMonitor
    let isPlaying: Bool
    var side: CGFloat = 11
    var main: CGFloat = 15
    var spacing: CGFloat = 4

    var body: some View {
        HStack(spacing: spacing) {
            TransportButton(icon: "backward.fill", size: side, label: "Bài trước", dimmed: true) {
                music.send(.previous)
            }
            TransportButton(icon: isPlaying ? "pause.fill" : "play.fill", size: main,
                            label: isPlaying ? "Tạm dừng" : "Phát") {
                music.send(.toggle)
            }
            TransportButton(icon: "forward.fill", size: side, label: "Bài tiếp", dimmed: true) {
                music.send(.next)
            }
        }
    }
}

struct TransportButton: View {
    let icon: String
    let size: CGFloat
    let label: String
    var dimmed = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(.white.opacity(dimmed ? 0.78 : 1))
                // Khung cố định: đổi play ↔ pause không làm các nút xê dịch; vùng bấm vẫn đủ rộng.
                .frame(width: size + sc(16), height: size + sc(14))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableButtonStyle())
        .accessibilityLabel(label)
    }
}

/// Dòng phụ: nghệ sĩ (xám) · app đang phát (mờ hơn).
@MainActor
private func musicSubtitle(_ track: NowPlayingTrack, music: NowPlayingMonitor) -> Text {
    let app = music.appName(for: track.bundleID)
    let artist = track.artist.isEmpty ? track.album : track.artist
    if artist.isEmpty {
        return Text(app ?? "Đang phát").foregroundColor(Color(white: 0.55))
    }
    guard let app else {
        return Text(artist).foregroundColor(Color(white: 0.55))
    }
    return Text(artist).foregroundColor(Color(white: 0.55))
        + Text("  ·  \(app)").foregroundColor(Color(white: 0.34))
}

// MARK: - Rê chuột vào: tên bài + nút điều khiển

struct MusicPeekRow: View {
    @ObservedObject var music: NowPlayingMonitor

    var body: some View {
        if let track = music.track {
            HStack(spacing: sc(10)) {
                ArtworkView(image: music.artwork, accent: music.accent, size: sc(36), radius: sc(9))
                VStack(alignment: .leading, spacing: sc(1)) {
                    Text(track.title)
                        .font(.system(size: sc(13), weight: .semibold))
                        .foregroundStyle(.white)
                    musicSubtitle(track, music: music)
                        .font(.system(size: sc(11), weight: .medium))
                }
                .lineLimit(1)
                Spacer(minLength: sc(6))
                TransportControls(music: music, isPlaying: track.isPlaying, side: sc(11), main: sc(15), spacing: sc(4))
                WaveformView(playing: track.isPlaying, color: music.accent)
                    .frame(width: sc(14), height: sc(12))
                    .padding(.leading, sc(4))
            }
            .frame(height: sc(36))
        }
    }
}

// MARK: - Mở rộng: mục Đang phát ở tab Chính

struct NowPlayingSection: View {
    @ObservedObject var music: NowPlayingMonitor

    var body: some View {
        if let track = music.track {
            HStack(spacing: sc(12)) {
                // Bấm bìa đĩa để mở app đang phát, như trên iPhone.
                Button {
                    music.openPlayer()
                } label: {
                    ArtworkView(image: music.artwork, accent: music.accent, size: sc(54), radius: sc(12))
                }
                .buttonStyle(PressableButtonStyle())
                .help("Mở app đang phát")

                VStack(alignment: .leading, spacing: sc(6)) {
                    HStack(spacing: sc(10)) {
                        VStack(alignment: .leading, spacing: sc(1)) {
                            HStack(spacing: sc(7)) {
                                Text(track.title)
                                    .font(.system(size: sc(14), weight: .semibold))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                WaveformView(playing: track.isPlaying, color: music.accent)
                                    .frame(width: sc(12), height: sc(9))
                            }
                            musicSubtitle(track, music: music)
                                .font(.system(size: sc(11), weight: .medium))
                                .lineLimit(1)
                        }
                        Spacer(minLength: sc(10))
                        TransportControls(music: music, isPlaying: track.isPlaying,
                                          side: sc(12), main: sc(17), spacing: sc(6))
                    }
                    MusicProgress(track: track) { music.seek(to: $0) }
                }
            }
            .frame(height: sc(54))
        }
    }
}

/// Thanh tiến độ: đã nghe — thanh — còn lại. Kéo hoặc bấm để tua.
/// Chỉ đếm mỗi giây khi phần mở rộng đang mở.
struct MusicProgress: View {
    let track: NowPlayingTrack
    let onSeek: (Double) -> Void
    @State private var dragFraction: Double?

    var body: some View {
        if let duration = track.duration, duration > 0 {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let position = track.position(at: context.date) ?? 0
                let fraction = dragFraction ?? min(max(position / duration, 0), 1)
                HStack(spacing: sc(7)) {
                    // Rộng theo chữ (video dài có giờ, "1:02:03"), tối thiểu 30 cho khỏi nhảy.
                    Text(Self.format(fraction * duration))
                        .fixedSize()
                        .frame(minWidth: sc(30), alignment: .leading)
                    GeometryReader { geometry in
                        let width = geometry.size.width
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.12))
                            Capsule().fill(Color.white.opacity(0.8))
                                .frame(width: width * fraction)
                        }
                        // Mảnh lúc thường, dày lên khi đang kéo để dễ thấy chỗ tua tới.
                        .frame(height: dragFraction == nil ? 3 : 5)
                        .frame(maxHeight: .infinity)
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { gesture in
                                    dragFraction = min(max(gesture.location.x / max(width, 1), 0), 1)
                                }
                                .onEnded { _ in
                                    if let dragFraction {
                                        onSeek(dragFraction * duration)
                                    }
                                    dragFraction = nil
                                }
                        )
                        .animation(.easeOut(duration: 0.12), value: dragFraction == nil)
                    }
                    .frame(height: sc(10))
                    Text("−" + Self.format(duration - fraction * duration))
                        .fixedSize()
                        .frame(minWidth: sc(34), alignment: .trailing)
                }
                .font(.system(size: sc(9.5), weight: .medium, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(Color(white: 0.42))
            }
        }
    }

    static func format(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded()))
        if total >= 3600 {
            return String(format: "%d:%02d:%02d", total / 3600, (total % 3600) / 60, total % 60)
        }
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
