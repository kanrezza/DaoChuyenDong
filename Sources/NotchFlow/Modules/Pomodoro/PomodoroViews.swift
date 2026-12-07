import SwiftUI

/// Cánh trái của notch khi đang có Pomodoro: vòng nhỏ + thời gian còn lại.
struct PomodoroCompact: View {
    @ObservedObject var pomodoro: PomodoroTimer

    var body: some View {
        HStack(spacing: 4) {
            // Vòng chỉ cần nhích mỗi 15 giây; con số thì SwiftUI tự đếm.
            TimelineView(.periodic(from: .now, by: 15)) { context in
                MiniRing(fraction: pomodoro.progress(at: context.date))
            }
            .frame(width: 13, height: 13)
            PomodoroTimeText(pomodoro: pomodoro, size: 12)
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
                .stroke(Color.orange.opacity(0.3), lineWidth: 2.5)
            Circle()
                .trim(from: 0, to: max(0.001, fraction))
                .stroke(Color.orange, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
    }
}

/// Thời gian còn lại: đang chạy thì đếm ngược bằng đồng hồ của hệ thống (không cần timer riêng),
/// tạm dừng hoặc chưa chạy thì là số cố định.
struct PomodoroTimeText: View {
    @ObservedObject var pomodoro: PomodoroTimer
    let size: CGFloat

    var body: some View {
        Group {
            if let end = pomodoro.endDate {
                let now = Date()
                Text(timerInterval: now...max(end, now), countsDown: true, showsHours: false)
            } else {
                Text(Self.format(pomodoro.remaining()))
            }
        }
        .font(.system(size: size, weight: .bold, design: .rounded))
        .monospacedDigit()
        .lineLimit(1)
    }

    static func format(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

/// Ô Pomodoro trong phần mở rộng.
struct PomodoroTile: View {
    @ObservedObject var pomodoro: PomodoroTimer

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("\(pomodoro.phase.title) · \(pomodoro.sessionLabel)")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.orange)
                .lineLimit(1)
            PomodoroTimeText(pomodoro: pomodoro, size: 30)
                .foregroundStyle(Color.orange)
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                CircleButton(icon: pomodoro.isRunning ? "pause.fill" : "play.fill",
                             fill: .orange, foreground: .black,
                             label: pomodoro.isRunning ? "Tạm dừng" : "Bắt đầu") {
                    pomodoro.toggle()
                }
                CircleButton(icon: "forward.fill", fill: Color(white: 0.22), foreground: .white,
                             label: "Bỏ qua") {
                    pomodoro.skip()
                }
                if pomodoro.isActive {
                    CircleButton(icon: "stop.fill", fill: Color(white: 0.22), foreground: .white,
                                 label: "Dừng hẳn") {
                        pomodoro.reset()
                    }
                }
            }
        }
        .tileBackground()
    }
}

struct CircleButton: View {
    let icon: String
    let fill: Color
    let foreground: Color
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(foreground)
                .frame(width: 30, height: 30)
                .background(Circle().fill(fill))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .help(label)
    }
}
