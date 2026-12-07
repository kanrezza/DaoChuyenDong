import SwiftUI

private let awakeBlue = Color(red: 0.25, green: 0.61, blue: 1)

/// Cánh phải của notch khi đang giữ máy thức.
struct KeepAwakeCompact: View {
    var body: some View {
        Image(systemName: "cup.and.saucer.fill")
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(awakeBlue)
            .accessibilityLabel("Đang giữ máy thức")
    }
}

/// Ô Giữ máy thức trong phần mở rộng.
struct KeepAwakeTile: View {
    @ObservedObject var keepAwake: KeepAwake

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 0) {
                Image(systemName: "cup.and.saucer.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(keepAwake.isActive ? awakeBlue : Color(white: 0.25)))
                Spacer(minLength: 0)
                SwitchButton(isOn: keepAwake.isActive, label: "Giữ máy thức") {
                    keepAwake.toggle()
                }
            }
            Text("Giữ máy thức")
                .font(.system(size: 14, weight: .semibold))
                .lineLimit(1)
            status
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer(minLength: 0)
            Button {
                keepAwake.cycleOption()
            } label: {
                HStack(spacing: 3) {
                    Text(keepAwake.option.label)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 8, weight: .bold))
                }
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Capsule().fill(Color(white: 0.2)))
            }
            .buttonStyle(.plain)
            .help("Đổi thời lượng")
        }
        .tileBackground()
    }

    @ViewBuilder private var status: some View {
        if keepAwake.isActive, let until = keepAwake.until {
            let now = Date()
            HStack(spacing: 3) {
                Text("Còn")
                Text(timerInterval: now...max(until, now), countsDown: true, showsHours: true)
                    .monospacedDigit()
            }
        } else if keepAwake.isActive {
            Text("Đến khi tắt")
        } else {
            Text("Đang tắt")
        }
    }
}

/// Công tắc kiểu iOS.
struct SwitchButton: View {
    let isOn: Bool
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Capsule()
                .fill(isOn ? Color.green : Color(white: 0.3))
                .frame(width: 40, height: 24)
                .overlay(alignment: isOn ? .trailing : .leading) {
                    Circle()
                        .fill(Color.white)
                        .padding(2)
                }
        }
        .buttonStyle(.plain)
        .animation(.easeOut(duration: 0.15), value: isOn)
        .accessibilityLabel(label)
        .accessibilityValue(isOn ? "Bật" : "Tắt")
    }
}
