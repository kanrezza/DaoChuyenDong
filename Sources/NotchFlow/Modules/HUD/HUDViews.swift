import SwiftUI

/// Nội dung HUD trên notch khi bấm phím âm lượng hoặc độ sáng.
enum HUDInfo: Equatable {
    case volume(level: Float, muted: Bool)
    case brightness(builtIn: Float?, external: Float?, externalName: String?)

    /// Hai hàng (màn tích hợp + màn ngoài) thì notch cao hơn một chút.
    var rowCount: Int {
        switch self {
        case .volume:
            return 1
        case let .brightness(builtIn, external, _):
            return (builtIn == nil ? 0 : 1) + (external == nil ? 0 : 1)
        }
    }
}

/// HUD gọn kiểu Dynamic Island: biểu tượng nhỏ, thanh mảnh, số nhỏ, không chữ.
struct HUDView: View {
    let info: HUDInfo

    var body: some View {
        switch info {
        case let .volume(level, muted):
            HUDRow(icon: Self.volumeIcon(level: level, muted: muted),
                   value: muted ? 0 : level,
                   dimmed: muted)
        case let .brightness(builtIn, external, _):
            if let builtIn, let external {
                // Hai màn: phân biệt bằng biểu tượng máy và màn rời thay cho nhãn chữ.
                VStack(spacing: sc(6)) {
                    HUDRow(icon: "laptopcomputer", value: builtIn)
                    HUDRow(icon: "display", value: external)
                }
            } else if let value = builtIn ?? external {
                HUDRow(icon: value < 0.5 ? "sun.min.fill" : "sun.max.fill", value: value)
            }
        }
    }

    static func volumeIcon(level: Float, muted: Bool) -> String {
        if muted || level <= 0 { return "speaker.slash.fill" }
        if level < 0.34 { return "speaker.wave.1.fill" }
        if level < 0.67 { return "speaker.wave.2.fill" }
        return "speaker.wave.3.fill"
    }
}

struct HUDRow: View {
    let icon: String
    let value: Float
    var dimmed = false

    var body: some View {
        let clamped = CGFloat(min(max(value, 0), 1))
        HStack(spacing: sc(9)) {
            Image(systemName: icon)
                .font(.system(size: sc(11), weight: .semibold))
                .foregroundStyle(.white.opacity(dimmed ? 0.45 : 0.85))
                // Khung cố định để thanh không xê dịch khi biểu tượng loa đổi số vạch.
                .frame(width: sc(18), alignment: .center)
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.16))
                    Capsule().fill(Color.white.opacity(dimmed ? 0.4 : 1))
                        .frame(width: max(geometry.size.width * clamped, clamped > 0 ? sc(4) : 0))
                }
            }
            .frame(height: sc(4))
            .animation(.easeOut(duration: 0.12), value: clamped)
            Text("\(Int((value * 100).rounded()))")
                .font(.system(size: sc(10.5), weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.6))
                .frame(width: sc(22), alignment: .trailing)
        }
        .frame(height: sc(16))
    }
}
