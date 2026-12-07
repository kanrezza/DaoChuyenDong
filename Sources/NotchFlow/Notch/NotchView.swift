import AppKit
import SwiftUI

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
            NotchContent(state: state,
                         notchSize: model.geometry.notchSize,
                         closedSize: model.bodySize(for: .closed),
                         peekSize: model.bodySize(for: .peek),
                         openSize: model.bodySize(for: .open),
                         banner: model.banner,
                         hasWings: hasWings,
                         health: model.health,
                         pomodoro: pomodoro,
                         keepAwake: keepAwake)
        }
        .frame(width: size.width + shoulder * 2, height: size.height, alignment: .top)
        .clipShape(shape)
        // Hai cánh mọc ra / thu vào khi bật hoặc tắt Pomodoro, giữ máy thức.
        .animation(.spring(response: 0.4, dampingFraction: 0.8), value: hasWings)
        .opacity(visible ? 1 : 0)
        .contentShape(shape)
        .onTapGesture { model.tapped() }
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
    let notchSize: CGSize
    let closedSize: CGSize
    let peekSize: CGSize
    let openSize: CGSize
    let banner: NotchBanner?
    let hasWings: Bool
    let health: MacHealthMonitor
    let pomodoro: PomodoroTimer
    let keepAwake: KeepAwake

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
        switch state {
        case .closed:
            if hasWings {
                CompactWings(pomodoro: pomodoro, keepAwake: keepAwake, notchSize: notchSize)
                    .frame(width: closedSize.width, height: closedSize.height)
                    .transition(.opacity)
            } else {
                Color.clear
                    .frame(width: 1, height: 1)
            }
        case .peek:
            Group {
                if let banner {
                    BannerRow(banner: banner)
                } else {
                    HealthPeekRow(health: health)
                }
            }
            .padding(.top, notchSize.height + 4)
            .padding(.horizontal, 20)
            .frame(width: peekSize.width, height: peekSize.height, alignment: .top)
            .transition(appear)
        case .open:
            OpenView(notchWidth: notchSize.width, health: health, pomodoro: pomodoro, keepAwake: keepAwake)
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
        }
        .frame(height: 40)
    }
}

// MARK: - Mở rộng

struct OpenView: View {
    let notchWidth: CGFloat
    let health: MacHealthMonitor
    let pomodoro: PomodoroTimer
    let keepAwake: KeepAwake

    var body: some View {
        VStack(spacing: 14) {
            // Hàng trên cùng nằm hai bên camera: tab bên trái; ngày và cài đặt bên phải.
            HStack(spacing: 0) {
                TabPills()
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

            HStack(spacing: 12) {
                MachineTile(health: health)
                    .frame(width: 210)
                PomodoroTile(pomodoro: pomodoro)
                BatteryTile(health: health)
                KeepAwakeTile(keepAwake: keepAwake)
            }
        }
        .foregroundStyle(.white)
    }
}

struct TabPills: View {
    private let tabs = ["Chính", "Kệ file", "Màn hình"]

    var body: some View {
        HStack(spacing: 2) {
            ForEach(tabs, id: \.self) { tab in
                Text(tab)
                    .font(.system(size: 12, weight: tab == "Chính" ? .semibold : .medium))
                    .foregroundStyle(tab == "Chính" ? Color.white : Color(white: 0.56))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(tab == "Chính" ? Color(white: 0.23) : Color.clear))
            }
        }
        .padding(3)
        .background(Capsule().fill(Color(white: 0.11)))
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
