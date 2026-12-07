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

    var body: some View {
        let state = model.state
        let size = model.bodySize(for: state)
        let shoulder = model.topRadius(for: state)
        let shape = NotchShape(topRadius: shoulder, bottomRadius: model.bottomRadius(for: state))
        let hasWings = model.hasCompactActivity
        // Màn ngoài không có notch thật: lúc thu gọn mà không có hoạt động thì không vẽ gì cả.
        let visible = state != .closed || model.geometry.hasNotch || hasWings

        ZStack(alignment: .top) {
            Color.black
            NotchContent(state: state, model: model, hasWings: hasWings)
        }
        .frame(width: size.width + shoulder * 2, height: size.height, alignment: .top)
        .clipShape(shape)
        // Hai cánh mọc ra / thu vào khi bật hoặc tắt Pomodoro, giữ máy thức.
        .animation(.spring(response: 0.4, dampingFraction: 0.8), value: hasWings)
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
            if hasWings {
                let closedSize = model.bodySize(for: .closed)
                CompactWings(pomodoro: model.pomodoro, keepAwake: model.keepAwake, notchSize: notchSize)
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
                            BannerRow(banner: banner)
                        } else {
                            HealthPeekRow(health: model.health)
                        }
                    }
                    .padding(.top, notchSize.height + 4)
                    .padding(.horizontal, 20)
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
    let notchSize: CGSize

    var body: some View {
        HStack(spacing: 0) {
            ZStack(alignment: .leading) {
                if pomodoro.isActive {
                    PomodoroCompact(pomodoro: pomodoro)
                        .padding(.leading, 8)
                }
            }
            .frame(width: NotchViewModel.wingWidth, alignment: .leading)
            // Vùng camera: để trống.
            Color.clear
                .frame(width: notchSize.width)
            ZStack(alignment: .trailing) {
                if keepAwake.isActive {
                    KeepAwakeCompact()
                        .padding(.trailing, 10)
                }
            }
            .frame(width: NotchViewModel.wingWidth, alignment: .trailing)
        }
        .frame(height: notchSize.height)
    }
}

// MARK: - Thông báo

struct BannerRow: View {
    let banner: NotchBanner

    var body: some View {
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

// MARK: - Mở rộng

struct OpenView: View {
    @ObservedObject var model: NotchViewModel
    @ObservedObject var shelf: FileShelf
    let notchWidth: CGFloat

    init(model: NotchViewModel, notchWidth: CGFloat) {
        _model = ObservedObject(wrappedValue: model)
        _shelf = ObservedObject(wrappedValue: model.shelf)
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
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(Color(white: 0.12)))
            }
            .frame(height: 28)

            switch model.tab {
            case .main:
                HStack(spacing: 12) {
                    MachineTile(health: model.health)
                        .frame(width: 210)
                    PomodoroTile(pomodoro: model.pomodoro)
                    BatteryTile(health: model.health)
                    KeepAwakeTile(keepAwake: model.keepAwake)
                }
            case .shelf:
                ShelfView(shelf: shelf, targeted: model.dropTargeted) {
                    model.beginDragOut()
                }
            case .display:
                ControlsTabView(display: model.display, sound: model.sound)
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
            ForEach(OpenTab.allCases, id: \.self) { tab in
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
            .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Color(white: 0.11)))
    }
}
