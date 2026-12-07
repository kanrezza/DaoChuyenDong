import SwiftUI

/// Hai cánh notch lúc có thông báo thiết bị: trái là biểu tượng + chữ, phải là % pin + hình viên pin.
/// Notch vẫn cao bằng notch thật, chỉ dài ra hai bên rồi tự thu lại.
struct ActivityWings: View {
    let activity: IslandActivity
    let notchSize: CGSize

    var body: some View {
        let wing = activity.wingWidth
        HStack(spacing: 0) {
            HStack(spacing: 6) {
                leading
            }
            .padding(.leading, 10)
            .frame(width: wing, alignment: .leading)
            // Vùng camera: để trống.
            Color.clear
                .frame(width: notchSize.width)
            HStack(spacing: 5) {
                trailing
            }
            .padding(.trailing, 11)
            .frame(width: wing, alignment: .trailing)
        }
        .frame(height: notchSize.height)
    }

    @ViewBuilder private var leading: some View {
        switch activity {
        case let .charging(_, isCharging):
            Image(systemName: "bolt.fill")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(Color.green)
            Text(isCharging ? "Đang sạc" : "Đã cắm sạc")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
        case .lowBattery:
            Image(systemName: "battery.25")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(Color.red)
            Text("Pin yếu")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
        case let .headphones(name, icon, _):
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white)
            Text(name)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .truncationMode(.tail)
        case let .privacy(camera, _):
            PrivacyDot(camera: camera)
            Text(camera ? "Camera" : "Micro")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
        }
    }

    @ViewBuilder private var trailing: some View {
        switch activity {
        case let .charging(percent, _):
            Text("\(percent)%")
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(Color.green)
            BatteryGlyph(percent: percent, tint: .green)
        case let .lowBattery(percent):
            Text("\(percent)%")
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(Color.red)
            BatteryGlyph(percent: percent, tint: .red)
        case let .headphones(_, _, battery):
            if let value = battery?.display {
                let tint: Color = value <= 20 ? .red : .green
                Text("\(value)%")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(tint)
                BatteryGlyph(percent: value, tint: tint)
            } else {
                Text("Đã kết nối")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color(white: 0.6))
                    .lineLimit(1)
            }
        case let .privacy(camera, app):
            Text(app ?? "đang bật")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(camera ? PrivacyDot.cameraColor : PrivacyDot.micColor)
                .lineLimit(1)
                .truncationMode(.tail)
        }
    }
}

/// Chấm đèn riêng tư: xanh lá khi camera bật, cam khi chỉ micro bật (giống iPhone và macOS).
struct PrivacyDot: View {
    let camera: Bool

    static let cameraColor = Color(red: 0.2, green: 0.84, blue: 0.29)
    static let micColor = Color(red: 1, green: 0.62, blue: 0.04)

    var body: some View {
        Circle()
            .fill(camera ? Self.cameraColor : Self.micColor)
            .frame(width: 7, height: 7)
            .accessibilityLabel(camera ? "Camera đang bật" : "Micro đang bật")
    }
}

/// Cánh trái lúc đang quay màn hình: chấm đỏ + thời gian đã quay (SwiftUI tự đếm mỗi giây,
/// không chạy hiệu ứng liên tục cho đỡ tốn CPU trong lúc quay).
struct RecordingWing: View {
    let startedAt: Date

    var body: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(Color.red)
                .frame(width: 7, height: 7)
            Text(timerInterval: startedAt...Date.distantFuture, countsDown: false, showsHours: false)
                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(Color.red)
                .lineLimit(1)
        }
        .accessibilityLabel("Đang quay màn hình")
    }
}

/// Rê chuột vào lúc đang quay: thời gian đã quay + nút Dừng (như bấm ⌘⌃⎋).
struct RecordingPeekRow: View {
    @ObservedObject var recording: ScreenRecordingWatcher

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "record.circle.fill")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 32, height: 32)
                .background(Circle().fill(Color.red))
            VStack(alignment: .leading, spacing: 1) {
                Text("Đang quay màn hình")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                if let start = recording.startedAt {
                    Text(timerInterval: start...Date.distantFuture, countsDown: false, showsHours: true)
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(Color(white: 0.55))
                }
            }
            .lineLimit(1)
            Spacer(minLength: 6)
            TilePrimaryButton(icon: "stop.fill", title: "Dừng", fill: .red, foreground: .white) {
                recording.stopRecording()
            }
        }
        .frame(height: 40)
    }
}

/// Viên pin nhỏ tự vẽ (giống biểu tượng pin trên menu bar), phần đầy theo %.
struct BatteryGlyph: View {
    let percent: Int
    let tint: Color

    var body: some View {
        let fraction = CGFloat(min(max(percent, 0), 100)) / 100
        HStack(spacing: 1) {
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .stroke(Color.white.opacity(0.35), lineWidth: 1)
                RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                    .fill(tint)
                    .frame(width: max(2, 17 * fraction), height: 7)
                    .padding(.leading, 2)
            }
            .frame(width: 22, height: 11)
            RoundedRectangle(cornerRadius: 1)
                .fill(Color.white.opacity(0.35))
                .frame(width: 1.5, height: 4)
        }
        .accessibilityLabel("Pin \(percent) phần trăm")
    }
}
