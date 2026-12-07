import AppKit
import SwiftUI

/// Toàn bộ nội dung vẽ trong cửa sổ notch.
struct NotchView: View {
    @ObservedObject var model: NotchViewModel

    var body: some View {
        let state = model.state
        let size = model.bodySize(for: state)
        let shoulder = model.topRadius(for: state)
        // Màn ngoài không có notch thật: lúc thu gọn thì không vẽ gì cả.
        let visible = state != .closed || model.geometry.hasNotch

        ZStack(alignment: .top) {
            NotchShape(topRadius: shoulder, bottomRadius: model.bottomRadius(for: state))
                .fill(Color.black)
                .frame(width: size.width + shoulder * 2, height: size.height)
                .shadow(color: .black.opacity(state == .closed ? 0 : 0.4), radius: 16, x: 0, y: 8)
                .opacity(visible ? 1 : 0)

            NotchContent(state: state, notchSize: model.geometry.notchSize)
                .frame(width: size.width, height: size.height, alignment: .top)
                .clipped()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .contentShape(Rectangle())
        .onTapGesture { model.tapped() }
        .contextMenu {
            Button("Thu gọn") { model.forceClose() }
            Divider()
            Button("Thoát NotchFlow") { NSApp.terminate(nil) }
        }
        .environment(\.locale, Locale(identifier: "vi_VN"))
        .preferredColorScheme(.dark)
    }
}

/// Nội dung bên trong theo từng trạng thái.
struct NotchContent: View {
    let state: NotchState
    let notchSize: CGSize

    var body: some View {
        switch state {
        case .closed:
            Color.clear
        case .peek:
            PeekView()
                .padding(.top, notchSize.height + 2)
                .padding(.horizontal, 22)
                .transition(.opacity)
        case .open:
            OpenView(notchWidth: notchSize.width)
                .padding(.top, 8)
                .padding(.horizontal, 22)
                .padding(.bottom, 18)
                .transition(.opacity)
        }
    }
}

// MARK: - Xem nhanh

struct PeekView: View {
    var body: some View {
        // Chỉ cập nhật mỗi phút, và chỉ khi đang hiện.
        TimelineView(.everyMinute) { context in
            HStack(spacing: 10) {
                Image(systemName: "clock.fill")
                    .foregroundStyle(Color.orange)
                Text(context.date, format: .dateTime.hour().minute())
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                Spacer(minLength: 12)
                Text(context.date, format: .dateTime.weekday(.wide).day().month(.wide))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .foregroundStyle(.white)
            .frame(height: 40)
        }
    }
}

// MARK: - Mở rộng

struct OpenView: View {
    let notchWidth: CGFloat

    var body: some View {
        VStack(spacing: 14) {
            // Hàng trên cùng nằm hai bên camera: tab bên trái, cài đặt bên phải.
            HStack(spacing: 0) {
                TabPills()
                Spacer(minLength: notchWidth + 24)
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(Color(white: 0.12)))
            }
            .frame(height: 28)

            HStack(spacing: 12) {
                ClockTile()
                SoonTile(icon: "music.note", tint: Color(red: 1, green: 0.42, blue: 0.37),
                         title: "Nhạc", note: "Sắp có")
                SoonTile(icon: "gauge.with.dots.needle.33percent", tint: .blue,
                         title: "Sức khỏe máy", note: "Tuần 2")
                SoonTile(icon: "timer", tint: .orange,
                         title: "Pomodoro", note: "Tuần 2")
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

struct ClockTile: View {
    var body: some View {
        TimelineView(.everyMinute) { context in
            VStack(alignment: .leading, spacing: 4) {
                Text(context.date, format: .dateTime.hour().minute())
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .monospacedDigit()
                Text(context.date, format: .dateTime.weekday(.wide).day().month(.wide))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Color(white: 0.11)))
        }
    }
}

struct SoonTile: View {
    let icon: String
    let tint: Color
    let title: String
    let note: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 32, height: 32)
                .background(Circle().fill(tint))
            Spacer(minLength: 0)
            Text(title)
                .font(.system(size: 14, weight: .semibold))
            Text(note)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(tint)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Color(white: 0.11)))
    }
}
