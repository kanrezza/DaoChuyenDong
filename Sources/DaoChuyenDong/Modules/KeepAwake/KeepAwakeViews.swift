import SwiftUI

private let awakeBlue = Color(red: 0.25, green: 0.61, blue: 1)

/// Cánh phải của notch khi đang giữ máy thức.
struct KeepAwakeCompact: View {
    var body: some View {
        Image(systemName: "cup.and.saucer.fill")
            .font(.system(size: sc(12), weight: .semibold))
            .foregroundStyle(awakeBlue)
            .accessibilityLabel("Đang giữ máy thức")
    }
}

/// Ô Giữ máy thức trong phần mở rộng.
/// Số chính: "Tắt", thời gian còn lại, hoặc "Bật" (giữ đến khi tắt).
/// Đáy ô: nút Bật/Tắt có chữ + nút chọn thời lượng (chọn là bật luôn).
struct KeepAwakeTile: View {
    @ObservedObject var keepAwake: KeepAwake

    var body: some View {
        let tint = keepAwake.isActive ? awakeBlue : Color(white: 0.6)
        VStack(alignment: .leading, spacing: sc(6)) {
            TileHeader(icon: "cup.and.saucer.fill", title: "Giữ máy thức", tint: tint)
            value
                .font(TileStyle.value)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            HStack(spacing: sc(6)) {
                TilePrimaryButton(title: keepAwake.isActive ? "Tắt" : "Bật",
                                  fill: keepAwake.isActive ? Color(white: 0.2) : awakeBlue,
                                  foreground: .white) {
                    keepAwake.toggle()
                }
                PopupPill(text: keepAwake.option.label) {
                    PopupMenu.show(KeepAwake.options.enumerated().map { index, option in
                        PopupMenu.Item(title: option.label, checked: index == keepAwake.optionIndex) {
                            keepAwake.selectOption(index)
                        }
                    })
                }
                .help("Chọn thời lượng (chọn là bật luôn)")
            }
            .frame(height: sc(24))
        }
        .compactTile()
    }

    @ViewBuilder private var value: some View {
        if keepAwake.isActive, let until = keepAwake.until {
            let now = Date()
            Text(timerInterval: now...max(until, now), countsDown: true, showsHours: true)
                .foregroundStyle(awakeBlue)
        } else if keepAwake.isActive {
            Text("Bật")
                .foregroundStyle(awakeBlue)
        } else {
            Text("Tắt")
                .foregroundStyle(Color(white: 0.4))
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
                .frame(width: sc(40), height: sc(24))
                .overlay(alignment: isOn ? .trailing : .leading) {
                    Circle()
                        .fill(Color.white)
                        .padding(sc(2))
                }
        }
        .buttonStyle(.plain)
        .animation(.easeOut(duration: 0.15), value: isOn)
        .accessibilityLabel(label)
        .accessibilityValue(isOn ? "Bật" : "Tắt")
    }
}
