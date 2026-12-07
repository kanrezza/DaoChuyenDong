import SwiftUI

/// Tab Điều khiển: độ sáng các màn và âm lượng bên trái, độ phân giải bên phải.
/// Gọn kiểu Trung tâm điều khiển: thanh mảnh, biểu tượng nằm trong thanh, chữ nhỏ.
struct ControlsTabView: View {
    @ObservedObject var display: DisplayCenter
    @ObservedObject var sound: SoundCenter

    var body: some View {
        HStack(spacing: sc(12)) {
            levels
                .tileBackground()
            resolutions
                .tileBackground()
                .frame(width: sc(248))
        }
        .onAppear {
            display.refresh()
            display.reloadModes()
            sound.refresh()
        }
    }

    // MARK: - Độ sáng + âm lượng

    private var levels: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: sc(6)) {
                SectionHeader(title: "Độ sáng", detail: externalDetail)
                if let value = display.builtInBrightness {
                    LevelSlider(icon: display.external == nil ? "sun.max.fill" : "laptopcomputer",
                                value: value) { display.setBuiltIn($0) }
                }
                if let external = display.external {
                    LevelSlider(icon: "display",
                                value: external.brightness,
                                enabled: external.ddcChecked) { display.setExternal($0) }
                }
            }
            Spacer(minLength: sc(10))
            VStack(alignment: .leading, spacing: sc(6)) {
                SectionHeader(title: "Âm thanh",
                              detail: soundDetail,
                              detailIcon: sound.output?.symbol)
                LevelSlider(icon: HUDView.volumeIcon(level: sound.volume, muted: sound.muted),
                            value: sound.muted ? 0 : sound.volume,
                            enabled: sound.adjustable) { sound.set($0) }
            }
        }
    }

    private var externalDetail: String? {
        guard let external = display.external else { return nil }
        let method = external.ddcChecked
            ? (external.usesDDC ? "DDC" : "làm tối phần mềm")
            : "đang kiểm tra…"
        return "\(external.name) · \(method)"
    }

    private var soundDetail: String? {
        guard let output = sound.output else { return nil }
        return sound.adjustable ? output.name : "\(output.name) · tự chỉnh trên thiết bị"
    }

    // MARK: - Độ phân giải

    private var resolutions: some View {
        VStack(alignment: .leading, spacing: sc(12)) {
            if let id = display.builtInID {
                ResolutionRow(icon: "laptopcomputer",
                              name: "Màn tích hợp",
                              modes: display.modes[id],
                              onResolution: { display.select($0, for: id) },
                              onRate: { display.selectRate($0, for: id) })
            }
            if let external = display.external {
                let id = external.id
                ResolutionRow(icon: "display",
                              name: external.name,
                              modes: display.modes[id],
                              onResolution: { display.select($0, for: id) },
                              onRate: { display.selectRate($0, for: id) })
            } else {
                Spacer(minLength: 0)
                HStack(spacing: sc(5)) {
                    Image(systemName: "display")
                        .font(.system(size: sc(9), weight: .semibold))
                    Text("Cắm màn ngoài để chỉnh ở đây")
                        .lineLimit(1)
                }
                .font(.system(size: sc(10.5), weight: .medium))
                .foregroundStyle(Color(white: 0.36))
            }
        }
    }
}

/// Tiêu đề nhỏ của mỗi nhóm, kèm chi tiết mờ bên phải (tên màn, thiết bị phát).
struct SectionHeader: View {
    let title: String
    var detail: String? = nil
    var detailIcon: String? = nil

    var body: some View {
        HStack(spacing: sc(4)) {
            Text(title)
                .font(.system(size: sc(11), weight: .semibold))
                .foregroundStyle(Color(white: 0.62))
            Spacer(minLength: sc(8))
            if let detailIcon {
                Image(systemName: detailIcon)
                    .font(.system(size: sc(9), weight: .semibold))
            }
            if let detail {
                Text(detail)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .font(.system(size: sc(10.5), weight: .medium))
        .foregroundStyle(Color(white: 0.4))
        .frame(height: sc(14))
    }
}

/// Thanh trượt mảnh kiểu Trung tâm điều khiển: biểu tượng nằm trong phần sáng,
/// bấm hoặc kéo tới đâu thì giá trị theo tới đó; con số nhỏ bên phải.
struct LevelSlider: View {
    let icon: String
    let value: Float
    var enabled = true
    let onChange: (Float) -> Void

    /// Phần sáng luôn tối thiểu bằng chỗ biểu tượng để biểu tượng không rơi ra nền tối.
    private var knob: CGFloat { sc(26) }

    var body: some View {
        let clamped = CGFloat(min(max(value, 0), 1))
        HStack(spacing: sc(10)) {
            GeometryReader { geometry in
                let width = geometry.size.width
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.1))
                    Capsule().fill(Color.white.opacity(enabled ? 0.92 : 0.22))
                        .frame(width: max(knob, width * clamped))
                    Image(systemName: icon)
                        .font(.system(size: sc(10), weight: .bold))
                        .foregroundStyle(Color.black.opacity(enabled ? 0.62 : 0.45))
                        .frame(width: knob)
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { gesture in
                            guard enabled else { return }
                            let fraction = gesture.location.x / max(width, 1)
                            onChange(Float(min(max(fraction, 0), 1)))
                        }
                )
            }
            .frame(height: sc(22))
            .animation(.easeOut(duration: 0.1), value: clamped)
            Text(enabled ? "\(Int((value * 100).rounded()))" : "–")
                .font(.system(size: sc(11), weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(Color(white: 0.5))
                .frame(width: sc(24), alignment: .trailing)
        }
        .opacity(enabled ? 1 : 0.7)
        .accessibilityValue("\(Int((value * 100).rounded())) phần trăm")
    }
}

/// Một màn: tên nhỏ, rồi hai nút chọn độ phân giải và tần số quét.
struct ResolutionRow: View {
    let icon: String
    let name: String
    let modes: ModeInfo?
    let onResolution: (ResolutionChoice) -> Void
    let onRate: (Double) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: sc(6)) {
            HStack(spacing: sc(5)) {
                Image(systemName: icon)
                    .font(.system(size: sc(9), weight: .semibold))
                Text(name)
                    .lineLimit(1)
            }
            .font(.system(size: sc(11), weight: .semibold))
            .foregroundStyle(Color(white: 0.62))

            if let modes {
                HStack(spacing: sc(6)) {
                    PopupPill(text: modes.current?.label ?? "Độ phân giải") {
                        PopupMenu.show(modes.choices.map { choice in
                            PopupMenu.Item(title: choice.label, checked: choice == modes.current) {
                                onResolution(choice)
                            }
                        })
                    }
                    if modes.rates.count > 1 {
                        PopupPill(text: Self.rateLabel(modes.currentRate)) {
                            PopupMenu.show(modes.rates.map { rate in
                                PopupMenu.Item(title: Self.rateLabel(rate),
                                               checked: abs(rate - modes.currentRate) < 0.5) {
                                    onRate(rate)
                                }
                            })
                        }
                    } else {
                        Text(Self.rateLabel(modes.currentRate))
                            .font(.system(size: sc(10.5), weight: .medium))
                            .foregroundStyle(Color(white: 0.42))
                    }
                }
            }
        }
    }

    static func rateLabel(_ rate: Double) -> String {
        rate > 0 ? "\(Int(rate.rounded())) Hz" : "Tự động"
    }
}

/// Nút dạng viên thuốc mở menu hệ thống (tự vẽ, không dùng Menu của SwiftUI vì macOS bỏ mất nền).
struct PopupPill: View {
    let text: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: sc(4)) {
                Text(text)
                    .lineLimit(1)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: sc(7), weight: .bold))
                    .foregroundStyle(Color(white: 0.55))
            }
            .font(.system(size: sc(10.5), weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, sc(9))
            .padding(.vertical, sc(4))
            .background(Capsule().fill(Color.white.opacity(0.1)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .fixedSize()
    }
}
