import SwiftUI

/// Cánh trái của notch khi đang có Pomodoro: vòng nhỏ + thời gian còn lại.
struct PomodoroCompact: View {
    @ObservedObject var pomodoro: PomodoroTimer

    var body: some View {
        HStack(spacing: sc(4)) {
            // Vòng chỉ cần nhích mỗi 15 giây; con số thì SwiftUI tự đếm.
            TimelineView(.periodic(from: .now, by: 15)) { context in
                MiniRing(fraction: pomodoro.progress(at: context.date))
            }
            .frame(width: sc(13), height: sc(13))
            PomodoroTimeText(pomodoro: pomodoro, size: sc(12))
        }
        .foregroundStyle(Color.orange)
        .opacity(pomodoro.isPaused ? 0.6 : 1)
    }
}

struct MiniRing: View {
    let fraction: Double

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.orange.opacity(0.3), lineWidth: sc(2.5))
            Circle()
                .trim(from: 0, to: max(0.001, fraction))
                .stroke(Color.orange, style: StrokeStyle(lineWidth: sc(2.5), lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
    }
}

/// Thời gian còn lại: đang chạy thì đếm ngược bằng đồng hồ của hệ thống (không cần timer riêng),
/// tạm dừng hoặc chưa chạy thì là số cố định.
struct PomodoroTimeText: View {
    @ObservedObject var pomodoro: PomodoroTimer
    let size: CGFloat
    var weight: Font.Weight = .bold

    var body: some View {
        Group {
            if let end = pomodoro.endDate {
                let now = Date()
                Text(timerInterval: now...max(end, now), countsDown: true, showsHours: false)
            } else {
                Text(Self.format(pomodoro.remaining()))
            }
        }
        .font(.system(size: size, weight: weight, design: .rounded))
        .monospacedDigit()
        .lineLimit(1)
    }

    static func format(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

/// Ô Pomodoro trong phần mở rộng.
/// Chưa chạy: một nút "Bắt đầu" có chữ cho dễ bấm. Đang chạy: tạm dừng · bỏ qua · dừng hẳn.
struct PomodoroTile: View {
    @ObservedObject var pomodoro: PomodoroTimer

    var body: some View {
        VStack(alignment: .leading, spacing: sc(6)) {
            TileHeader(icon: "timer", title: "\(pomodoro.phase.title) · \(pomodoro.sessionLabel)", tint: .orange)
            PomodoroTimeText(pomodoro: pomodoro, size: sc(24), weight: .semibold)
                .foregroundStyle(Color.orange)
            Spacer(minLength: 0)
            HStack(spacing: sc(6)) {
                if pomodoro.isActive {
                    CircleButton(icon: pomodoro.isRunning ? "pause.fill" : "play.fill",
                                 fill: .orange, foreground: .black,
                                 label: pomodoro.isRunning ? "Tạm dừng" : "Tiếp tục", size: sc(24)) {
                        pomodoro.toggle()
                    }
                } else {
                    TilePrimaryButton(icon: "play.fill", title: "Bắt đầu", fill: .orange, foreground: .black) {
                        pomodoro.toggle()
                    }
                }
                CircleButton(icon: "forward.fill", fill: Color(white: 0.2), foreground: .white,
                             label: "Bỏ qua", size: sc(24)) {
                    pomodoro.skip()
                }
                if pomodoro.isActive {
                    CircleButton(icon: "stop.fill", fill: Color(white: 0.2), foreground: .white,
                                 label: "Dừng hẳn", size: sc(24)) {
                        pomodoro.reset()
                    }
                }
            }
            .frame(height: sc(24))
        }
        .compactTile()
    }
}

struct CircleButton: View {
    let icon: String
    let fill: Color
    let foreground: Color
    let label: String
    var size: CGFloat = 30
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: size * 0.4, weight: .bold))
                .foregroundStyle(foreground)
                .frame(width: size, height: size)
                .background(Circle().fill(fill))
                .contentShape(Circle())
        }
        .buttonStyle(PressableButtonStyle())
        .accessibilityLabel(label)
        .help(label)
    }
}
