import AppKit
import SwiftUI

/// Trang Cài đặt trong notch (nút ⚙︎ ở góc phải).
/// Trái: bật/tắt từng phần, tắt là phần đó dừng hẳn. Phải: mở cùng macOS, Pomodoro, phiên bản, Thoát.
struct SettingsView: View {
    @ObservedObject var settings: AppSettings
    @State private var launchAtLogin = false
    /// Ô bên trái: các tính năng, hoặc các tuỳ chọn khi dùng nhiều màn hình.
    @State private var page: SettingsPage = .features

    var body: some View {
        HStack(spacing: sc(10)) {
            VStack(alignment: .leading, spacing: sc(1)) {
                SettingsPagePicker(page: $page)
                switch page {
                case .features:
                    featureColumns
                case .screens:
                    screenColumns
                }
            }
            .compactTile()

            VStack(alignment: .leading, spacing: sc(2)) {
                SettingsSectionTitle(text: "Chung")
                SettingToggleRow(icon: "power", tint: .green, title: "Mở cùng macOS",
                                 isOn: Binding(get: { launchAtLogin }, set: { value in
                                     LaunchAtLogin.set(value)
                                     launchAtLogin = LaunchAtLogin.isEnabled
                                 }),
                                 enabled: LaunchAtLogin.isInstalled)
                    .help(LaunchAtLogin.isInstalled
                          ? "Tự mở Đảo Chuyển Động khi đăng nhập"
                          : "Cài bằng scripts/dev.sh run (vào /Applications) để bật")
                SettingToggleRow(icon: "display", tint: Color(red: 0.25, green: 0.55, blue: 1),
                                 title: "Ưu tiên màn ngoài", isOn: $settings.preferExternalScreen,
                                 enabled: !settings.islandFollowsMouse)
                    .help(settings.islandFollowsMouse
                          ? "Đang bật Đảo theo màn (Nhiều màn): đảo đi theo chuột"
                          : "Cắm màn ngoài là notch tự chuyển sang đó, rút ra thì về lại MacBook")
                scaleRow
                pomodoroRow
                Spacer(minLength: 0)
                HStack(spacing: sc(6)) {
                    Text("Đảo Chuyển Động \(Self.version)")
                        .font(.system(size: sc(10.5), weight: .medium))
                        .foregroundStyle(Color(white: 0.34))
                    Spacer(minLength: sc(6))
                    TilePrimaryButton(icon: "power", title: "Thoát", fill: Color(white: 0.2), foreground: .white) {
                        NSApp.terminate(nil)
                    }
                }
                .frame(height: sc(24))
            }
            .compactTile()
            .frame(width: sc(264))
        }
        .onAppear {
            launchAtLogin = LaunchAtLogin.isEnabled
        }
    }

    /// Tám công tắc chia hai cột cho gọn: cột trái là phần chính, cột phải là các loại thông báo.
    private var featureColumns: some View {
        HStack(alignment: .top, spacing: sc(14)) {
            VStack(alignment: .leading, spacing: sc(1)) {
                SettingToggleRow(icon: "music.note", tint: Color(red: 1, green: 0.27, blue: 0.42),
                                 title: "Nhạc", isOn: $settings.musicEnabled)
                    .help("Bìa đĩa, sóng nhạc, nút điều khiển trên notch")
                SettingToggleRow(icon: "speaker.wave.2.fill", tint: Color(red: 0.39, green: 0.47, blue: 0.62),
                                 title: "HUD phím", isOn: $settings.mediaKeysEnabled)
                    .help("HUD âm lượng và độ sáng dưới notch")
                SettingToggleRow(icon: "rectangle.on.rectangle", tint: Color(red: 0.55, green: 0.42, blue: 1),
                                 title: "⌥Tab", isOn: $settings.switcherEnabled)
                    .help("Bảng chuyển cửa sổ có ảnh xem trước")
                SettingToggleRow(icon: "bell.fill", tint: .orange,
                                 title: "Spotless", isOn: $settings.spotlessEnabled)
                    .help("Cảnh báo từ Spotless Mac")
            }
            VStack(alignment: .leading, spacing: sc(1)) {
                SettingToggleRow(icon: "bolt.fill", tint: .green,
                                 title: "Pin & tai nghe", isOn: $settings.deviceAlertsEnabled)
                    .help("Cắm sạc, pin yếu 20% / 10%, kết nối tai nghe Bluetooth")
                SettingToggleRow(icon: "arrow.down.circle.fill", tint: .blue,
                                 title: "Tải xong file", isOn: $settings.downloadsEnabled)
                    .help("Báo khi file trong thư mục Tải về vừa tải xong")
                SettingToggleRow(icon: "video.fill", tint: Color(red: 0.2, green: 0.78, blue: 0.35),
                                 title: "Camera & micro", isOn: $settings.privacyEnabled)
                    .help("Chấm xanh khi camera bật, chấm cam khi micro bật")
                SettingToggleRow(icon: "camera.viewfinder", tint: .red,
                                 title: "Chụp & quay", isOn: $settings.captureEnabled)
                    .help("Ảnh vừa chụp màn hình, đang quay màn hình")
                SettingToggleRow(icon: "externaldrive.fill", tint: Color(red: 0.45, green: 0.5, blue: 0.58),
                                 title: "Ổ cắm ngoài", isOn: $settings.drivesEnabled)
                    .help("Cắm ổ SSD, USB, thẻ nhớ: báo tốc độ kết nối và dung lượng trống")
            }
        }
    }

    /// Dùng nhiều màn hình: HUD, đảo, độ sáng, tab Điều khiển và ⌥Tab theo màn.
    private var screenColumns: some View {
        HStack(alignment: .top, spacing: sc(14)) {
            VStack(alignment: .leading, spacing: sc(1)) {
                SettingToggleRow(icon: "slider.horizontal.3", tint: Color(red: 0.39, green: 0.47, blue: 0.62),
                                 title: "HUD theo màn", isOn: $settings.hudFollowsMouse)
                    .help("HUD âm lượng và độ sáng hiện ở màn đang có chuột")
                SettingToggleRow(icon: "menubar.rectangle", tint: Color(red: 0.25, green: 0.55, blue: 1),
                                 title: "Đảo theo màn", isOn: $settings.islandFollowsMouse)
                    .help("Dynamic Island chuyển sang màn đang có chuột (bỏ qua Ưu tiên màn ngoài)")
                SettingToggleRow(icon: "sun.max.fill", tint: .orange,
                                 title: "Độ sáng từng màn", isOn: $settings.brightnessPerScreen)
                    .help("Phím độ sáng chỉ chỉnh màn đang có chuột; tắt thì chỉnh mọi màn cùng lúc")
                SettingToggleRow(icon: "display.2", tint: Color(red: 0.2, green: 0.7, blue: 0.75),
                                 title: "Mọi màn ngoài", isOn: $settings.allExternalDisplays)
                    .help("Tab Điều khiển có độ sáng và độ phân giải cho từng màn ngoài")
            }
            VStack(alignment: .leading, spacing: sc(1)) {
                SettingToggleRow(icon: "rectangle.split.2x1", tint: Color(red: 0.55, green: 0.42, blue: 1),
                                 title: "⌥Tab màn này", isOn: $settings.switcherThisScreen)
                    .help("Bảng ⌥Tab chỉ hiện cửa sổ nằm ở màn đang có chuột")
                SettingToggleRow(icon: "arrow.right.square", tint: Color(red: 0.55, green: 0.42, blue: 1),
                                 title: "⌥Tab đẩy màn", isOn: $settings.switcherMoveKey)
                    .help("Trong bảng ⌥Tab, bấm S để đẩy cửa sổ đang chọn sang màn kế bên")
            }
        }
    }

    /// Kích cỡ island: Vừa / Lớn / Rất lớn, chọn bằng menu của macOS.
    private var scaleRow: some View {
        HStack(spacing: sc(9)) {
            SettingIcon(icon: "textformat.size", tint: Color(red: 0.36, green: 0.36, blue: 0.9), isOn: true)
            Text("Kích cỡ")
                .font(.system(size: sc(12), weight: .medium))
                .lineLimit(1)
            Spacer(minLength: sc(6))
            PopupPill(text: settings.scaleLabel) {
                PopupMenu.show(AppSettings.scaleChoices.map { choice in
                    PopupMenu.Item(title: choice.label, checked: abs(choice.value - settings.islandScale) < 0.001) {
                        withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) {
                            settings.islandScale = choice.value
                        }
                    }
                })
            }
            .help("Phóng to cả Dynamic Island, hợp với màn ngoài lớn")
        }
        .frame(height: sc(22))
    }

    /// Pomodoro: phút tập trung và phút nghỉ, chọn bằng menu của macOS.
    private var pomodoroRow: some View {
        HStack(spacing: sc(9)) {
            SettingIcon(icon: "timer", tint: .orange, isOn: true)
            Text("Pomodoro")
                .font(.system(size: sc(12), weight: .medium))
                .lineLimit(1)
            Spacer(minLength: sc(6))
            PopupPill(text: "\(settings.focusMinutes) phút") {
                PopupMenu.show(AppSettings.focusChoices.map { minutes in
                    PopupMenu.Item(title: "Tập trung \(minutes) phút", checked: minutes == settings.focusMinutes) {
                        settings.focusMinutes = minutes
                    }
                })
            }
            .help("Thời gian tập trung")
            PopupPill(text: "nghỉ \(settings.breakMinutes)") {
                PopupMenu.show(AppSettings.breakChoices.map { minutes in
                    PopupMenu.Item(title: "Nghỉ ngắn \(minutes) phút", checked: minutes == settings.breakMinutes) {
                        settings.breakMinutes = minutes
                    }
                })
            }
            .help("Thời gian nghỉ ngắn (nghỉ dài luôn 15 phút)")
        }
        .frame(height: sc(22))
    }

    private static var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev"
    }
}

enum SettingsPage {
    case features
    case screens
}

/// Đầu ô bên trái: hai nút dạng viên thuốc (như hàng tab trên cùng) để đổi giữa "Tính năng" và "Nhiều màn".
struct SettingsPagePicker: View {
    @Binding var page: SettingsPage

    var body: some View {
        HStack(spacing: sc(2)) {
            item("Tính năng", icon: "switch.2", .features)
            item("Nhiều màn", icon: "display.2", .screens)
        }
        .padding(sc(2))
        .background(Capsule().fill(Color.white.opacity(0.06)))
        .padding(.bottom, sc(3))
    }

    private func item(_ title: String, icon: String, _ value: SettingsPage) -> some View {
        let selected = page == value
        return Button {
            withAnimation(.easeOut(duration: 0.15)) {
                page = value
            }
        } label: {
            HStack(spacing: sc(4)) {
                Image(systemName: icon)
                    .font(.system(size: sc(9), weight: .semibold))
                Text(title)
                    .font(.system(size: sc(11), weight: selected ? .semibold : .medium))
            }
            .foregroundStyle(selected ? Color.white : Color(white: 0.56))
            .padding(.horizontal, sc(9))
            .padding(.vertical, sc(3))
            .background(Capsule().fill(selected ? Color(white: 0.23) : Color.clear))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(value == .screens ? "Tuỳ chọn khi dùng nhiều màn hình" : "Bật/tắt từng tính năng")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct SettingsSectionTitle: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: sc(11), weight: .semibold))
            .foregroundStyle(Color(white: 0.48))
            .frame(height: sc(14), alignment: .topLeading)
    }
}

/// Ô biểu tượng có màu kiểu Cài đặt của Apple; tắt thì xám.
struct SettingIcon: View {
    let icon: String
    let tint: Color
    let isOn: Bool

    var body: some View {
        Image(systemName: icon)
            .font(.system(size: sc(10), weight: .semibold))
            .foregroundStyle(isOn ? Color.white : Color(white: 0.5))
            .frame(width: sc(20), height: sc(20))
            .background(RoundedRectangle(cornerRadius: sc(5.5), style: .continuous)
                .fill(isOn ? tint : Color(white: 0.18)))
    }
}

/// Một dòng bật/tắt: bấm vào bất kỳ chỗ nào trên dòng cũng đổi được.
struct SettingToggleRow: View {
    let icon: String
    let tint: Color
    let title: String
    @Binding var isOn: Bool
    var enabled = true

    var body: some View {
        Button {
            isOn.toggle()
        } label: {
            HStack(spacing: sc(9)) {
                SettingIcon(icon: icon, tint: tint, isOn: isOn && enabled)
                Text(title)
                    .font(.system(size: sc(12), weight: .medium))
                    .foregroundStyle(enabled ? Color.white : Color(white: 0.45))
                    .lineLimit(1)
                Spacer(minLength: sc(6))
                MiniSwitch(isOn: isOn && enabled)
            }
            .frame(height: sc(22))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(title)
        .accessibilityValue(isOn ? "Bật" : "Tắt")
    }
}

/// Công tắc nhỏ (chỉ để hiển thị; cả dòng mới là nút bấm).
struct MiniSwitch: View {
    let isOn: Bool

    var body: some View {
        Capsule()
            .fill(isOn ? Color.green : Color(white: 0.26))
            .frame(width: sc(30), height: sc(18))
            .overlay(alignment: isOn ? .trailing : .leading) {
                Circle()
                    .fill(Color.white)
                    .padding(sc(2))
            }
            .animation(.easeOut(duration: 0.15), value: isOn)
    }
}
