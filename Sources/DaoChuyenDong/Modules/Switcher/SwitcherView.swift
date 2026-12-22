import AppKit
import SwiftUI

enum SwitcherLayout {
    static let columnsMax = 5
    static let cardWidth: CGFloat = 184
    static let thumbHeight: CGFloat = 112
    static let cardHeight: CGFloat = 8 + 18 + 6 + thumbHeight + 8
    static let spacing: CGFloat = 10
    static let padding: CGFloat = 16
    static let footerHeight: CGFloat = 30

    static func columns(for count: Int) -> Int {
        max(1, min(columnsMax, count))
    }

    static func panelSize(for count: Int) -> CGSize {
        let cols = columns(for: count)
        let rows = max(1, Int((Double(count) / Double(columnsMax)).rounded(.up)))
        let width = CGFloat(cols) * cardWidth + CGFloat(cols - 1) * spacing + padding * 2
        let height = CGFloat(rows) * cardHeight + CGFloat(rows - 1) * spacing
            + padding * 2 + 12 + footerHeight
        return CGSize(width: width, height: height)
    }
}

@MainActor
final class SwitcherModel: ObservableObject {
    @Published var items: [WindowItem] = []
    @Published var selected = 0
    @Published var thumbnails: [CGWindowID: CGImage] = [:]
    @Published var hasScreenRecording = false
    /// Có phím S đẩy cửa sổ sang màn khác (đang cắm nhiều màn và bật trong Cài đặt).
    @Published var canMoveScreens = false

    /// Bấm chuột vào một ô.
    var onPick: ((Int) -> Void)?
    /// Nút Đóng trên ô: chỉ đóng cửa sổ đó.
    var onClose: ((Int) -> Void)?
    /// Nút Thoát trên ô: thoát hẳn app của cửa sổ đó.
    var onQuit: ((Int) -> Void)?
}

struct SwitcherView: View {
    @ObservedObject var model: SwitcherModel

    var body: some View {
        let columns = Array(repeating: GridItem(.fixed(SwitcherLayout.cardWidth), spacing: SwitcherLayout.spacing),
                            count: SwitcherLayout.columns(for: model.items.count))
        VStack(spacing: 12) {
            LazyVGrid(columns: columns, alignment: .leading, spacing: SwitcherLayout.spacing) {
                ForEach(Array(model.items.enumerated()), id: \.element.id) { index, item in
                    WindowCard(item: item,
                               image: model.thumbnails[item.id],
                               selected: index == model.selected,
                               canClose: WindowCatalog.canControl(item),
                               onClose: { model.onClose?(index) },
                               onQuit: { model.onQuit?(index) })
                        .contentShape(Rectangle())
                        .onTapGesture { model.onPick?(index) }
                }
            }
            SwitcherFooter(hasScreenRecording: model.hasScreenRecording, canMoveScreens: model.canMoveScreens)
                .frame(height: SwitcherLayout.footerHeight)
        }
        .padding(SwitcherLayout.padding)
        .background(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(Color(white: 0.1, opacity: 0.94))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .stroke(Color.white.opacity(0.08), lineWidth: 1)
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .environment(\.locale, Locale(identifier: "vi_VN"))
        .preferredColorScheme(.dark)
    }
}

struct WindowCard: View {
    let item: WindowItem
    let image: CGImage?
    let selected: Bool
    /// Đóng thẳng được không (cửa sổ chỉ thấy qua Dock hay ở Space khác thì không).
    var canClose = true
    var onClose: (() -> Void)?
    var onQuit: (() -> Void)?
    @State private var hovering = false

    private static let blue = Color(red: 0.04, green: 0.52, blue: 1)

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                if let icon = item.icon {
                    Image(nsImage: icon)
                        .resizable()
                        .frame(width: 18, height: 18)
                }
                Text(item.title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 0)
                if item.isMinimized {
                    Image(systemName: "minus.circle")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(height: 18)

            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.white.opacity(0.06))
                if let image {
                    Image(decorative: image, scale: 2)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .opacity(item.isMinimized ? 0.6 : 1)
                        .padding(4)
                } else if let icon = item.icon {
                    Image(nsImage: icon)
                        .resizable()
                        .frame(width: 52, height: 52)
                        .opacity(item.isMinimized ? 0.5 : 0.9)
                }
            }
            .frame(height: SwitcherLayout.thumbHeight)
            // Ô đang chọn (hoặc đang rê chuột): nút Đóng cửa sổ / Thoát app ở góc ảnh.
            .overlay(alignment: .topTrailing) {
                if selected || hovering {
                    HStack(spacing: 4) {
                        if canClose, let onClose {
                            CardActionButton(icon: "xmark", title: "Đóng",
                                             help: "Chỉ đóng cửa sổ này (W)", action: onClose)
                        }
                        if let onQuit {
                            CardActionButton(icon: "power", title: "Thoát",
                                             help: "Thoát hẳn \(item.appName) (Q)", destructive: true, action: onQuit)
                        }
                    }
                    .padding(6)
                    .transition(.opacity)
                }
            }
        }
        .padding(8)
        .frame(width: SwitcherLayout.cardWidth)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: selected || hovering)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(selected ? Self.blue.opacity(0.22) : Color.clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(selected ? Self.blue : Color.clear, lineWidth: 2)
        )
    }
}

/// Nút nhỏ dạng viên thuốc trên ô cửa sổ (Đóng / Thoát).
struct CardActionButton: View {
    let icon: String
    let title: String
    let help: String
    var destructive = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 8.5, weight: .bold))
                Text(title)
                    .font(.system(size: 10, weight: .semibold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Capsule().fill(destructive
                                       ? Color(red: 0.88, green: 0.24, blue: 0.24).opacity(0.95)
                                       : Color.black.opacity(0.7)))
            .overlay(Capsule().stroke(Color.white.opacity(0.16), lineWidth: 0.5))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
    }
}

struct SwitcherFooter: View {
    let hasScreenRecording: Bool
    var canMoveScreens = false

    var body: some View {
        HStack(spacing: 14) {
            Hint(key: "Tab", text: "tiếp")
            Hint(key: "⇧ Tab", text: "lùi")
            Hint(key: "← →", text: "di chuyển")
            Hint(key: "W", text: "đóng cửa sổ")
            Hint(key: "M", text: "thu nhỏ")
            Hint(key: "Q", text: "thoát app")
            if canMoveScreens {
                Hint(key: "S", text: "sang màn khác")
            }
            Hint(key: "Esc", text: "huỷ")
            if !hasScreenRecording {
                Text("Bật quyền Ghi màn hình để có ảnh xem trước")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color.orange)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

struct Hint: View {
    let key: String
    let text: String

    var body: some View {
        HStack(spacing: 5) {
            Text(key)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(RoundedRectangle(cornerRadius: 5).fill(Color.white.opacity(0.12)))
            Text(text)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
        }
    }
}
