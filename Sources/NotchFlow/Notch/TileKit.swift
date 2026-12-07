import SwiftUI

/// Khuôn chung cho các ô ở hàng dưới tab Chính: tiêu đề nhỏ có màu ở trên, số chính, nút ở đáy.
/// Mọi ô dùng chung cỡ chữ và khoảng cách nên hàng ô nhìn thẳng hàng, gọn.
enum TileStyle {
    // Tính lại mỗi lần dùng để theo Cài đặt → Kích cỡ.
    static var value: Font { .system(size: sc(24), weight: .semibold, design: .rounded) }
    static var detail: Font { .system(size: sc(11), weight: .medium) }
    static let detailColor = Color(white: 0.5)
    static var radius: CGFloat { sc(20) }
    static let fill = Color(white: 0.1)
}

extension View {
    /// Nền ô gọn: bo 20, đệm 12–13.
    func compactTile() -> some View {
        frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(.horizontal, sc(13))
            .padding(.vertical, sc(12))
            .background(RoundedRectangle(cornerRadius: TileStyle.radius, style: .continuous).fill(TileStyle.fill))
    }
}

/// Dòng tiêu đề của ô: biểu tượng + chữ cùng màu nhấn, phần phụ bên phải (nếu có).
struct TileHeader<Trailing: View>: View {
    let icon: String
    let title: String
    let tint: Color
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: sc(5)) {
            Image(systemName: icon)
                .font(.system(size: sc(10), weight: .bold))
            Text(title)
                .font(.system(size: sc(11.5), weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            Spacer(minLength: sc(4))
            trailing
        }
        .foregroundStyle(tint)
        .frame(height: sc(18))
    }
}

extension TileHeader where Trailing == EmptyView {
    init(icon: String, title: String, tint: Color) {
        self.init(icon: icon, title: title, tint: tint) { EmptyView() }
    }
}

/// Nút chính ở đáy ô: viên thuốc có chữ, dễ bấm hơn nút tròn chỉ có biểu tượng.
struct TilePrimaryButton: View {
    var icon: String?
    let title: String
    let fill: Color
    let foreground: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: sc(4)) {
                if let icon {
                    Image(systemName: icon)
                        .font(.system(size: sc(9), weight: .bold))
                }
                Text(title)
                    .lineLimit(1)
            }
            .font(.system(size: sc(11), weight: .semibold))
            .foregroundStyle(foreground)
            .padding(.horizontal, sc(10))
            .frame(height: sc(24))
            .background(Capsule().fill(fill))
            .contentShape(Capsule())
        }
        .buttonStyle(PressableButtonStyle())
        .fixedSize()
    }
}

/// Ô bấm được (vd ô Máy mở Spotless): lún nhẹ khi bấm.
struct TilePressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
