import AppKit
import SwiftUI

/// HUD âm lượng / độ sáng trên một màn không có đảo (Cài đặt → Nhiều màn → HUD theo màn).
/// Một cửa sổ nhỏ ở giữa mép trên màn đó: nở ra từ notch (thật hoặc ảo) giống HUD của đảo, tự thu lại sau 1,4 giây.
/// Cửa sổ chỉ được tạo lần đầu cần dùng; lúc không hiện thì không vẽ, không chạy gì.
@MainActor
final class ScreenHUDController {
    private let model = ScreenHUDModel()
    private var panel: NotchPanel?
    private var hideTask: Task<Void, Never>?
    /// Màn HUD đang (hoặc vừa) hiện.
    private(set) var displayID: CGDirectDisplayID?

    var isVisible: Bool { model.visible }

    func show(_ info: HUDInfo, on screen: NSScreen) {
        let panel = self.panel ?? makePanel()
        self.panel = panel
        if displayID != screen.displayID || !panel.isVisible {
            // Màn khác (hoặc lần đầu): đặt lại khung ở trạng thái thu gọn để HUD nở ra đúng chỗ.
            let geometry = NotchGeometry(screen: screen)
            model.visible = false
            model.geometry = geometry
            panel.setFrame(Self.frame(for: geometry), display: false)
            displayID = screen.displayID
        }
        panel.orderFrontRegardless()

        if model.visible {
            if model.info?.rowCount != info.rowCount {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.92)) {
                    model.info = info
                }
            } else {
                model.info = info
            }
        } else {
            model.info = info
            // Nhịp sau mới nở ra, để SwiftUI vẽ trạng thái thu gọn trước (không thì hiện ra luôn, không có hiệu ứng).
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, self.model.info != nil else { return }
                    withAnimation(.spring(response: 0.42, dampingFraction: 0.76)) {
                        self.model.visible = true
                    }
                }
            }
        }

        hideTask?.cancel()
        hideTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_400_000_000)
            guard let self, !Task.isCancelled else { return }
            self.hide()
        }
    }

    func hide() {
        hideTask?.cancel()
        hideTask = nil
        guard panel?.isVisible == true else { return }
        withAnimation(.spring(response: 0.3, dampingFraction: 0.92)) {
            model.visible = false
        }
        Task { @MainActor [weak self] in
            // Đợi hiệu ứng thu lại xong mới cất cửa sổ.
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard let self, !self.model.visible else { return }
            self.model.info = nil
            self.panel?.orderOut(nil)
        }
    }

    private func makePanel() -> NotchPanel {
        let panel = NotchPanel.make(frame: NSRect(x: 0, y: 0, width: 10, height: 10))
        // Chỉ để xem: chuột luôn đi xuyên qua xuống menu bar và app bên dưới.
        panel.ignoresMouseEvents = true
        let hosting = NSHostingView(rootView: ScreenHUDView(model: model))
        hosting.sizingOptions = []
        hosting.autoresizingMask = [.width, .height]
        panel.contentView = hosting
        return panel
    }

    /// Khung cố định, đủ cho HUD hai hàng ở cỡ lớn nhất cộng chỗ cho lò xo vượt đà.
    private static func frame(for geometry: NotchGeometry) -> NSRect {
        let scale = CGFloat(AppSettings.maxScale)
        let notch = geometry.notchSize
        let width = (notch.width + 62 * 2 * scale + 12 * 2 * scale + 60).rounded()
        let height = (notch.height + NotchViewModel.hudTwoRowExtra * scale + 24).rounded()
        return NSRect(x: (geometry.centerX - width / 2).rounded(),
                      y: geometry.topY - height,
                      width: width,
                      height: height)
    }
}

@MainActor
final class ScreenHUDModel: ObservableObject {
    @Published var info: HUDInfo?
    @Published var visible = false
    @Published var geometry: NotchGeometry?
}

/// Cùng dáng với HUD của đảo: rộng bằng notch cộng hai cánh, nhô xuống một dải mỏng dưới notch.
struct ScreenHUDView: View {
    @ObservedObject var model: ScreenHUDModel

    var body: some View {
        let notch = model.geometry?.notchSize ?? CGSize(width: sc(170), height: 24)
        let rows = model.info?.rowCount ?? 1
        let extra = rows > 1 ? NotchViewModel.hudTwoRowExtra : NotchViewModel.hudOneRowExtra
        let open = model.visible
        let size = open
            ? CGSize(width: notch.width + NotchViewModel.wingWidth * 2, height: notch.height + sc(extra))
            : notch
        let shoulder: CGFloat = open ? sc(10) : 6
        let shape = NotchShape(topRadius: shoulder, bottomRadius: open ? sc(16) : 10)

        ZStack(alignment: .top) {
            Color.black
            if open, let info = model.info {
                HUDView(info: info)
                    .padding(.top, notch.height + sc(6))
                    .padding(.horizontal, sc(16) + shoulder)
                    .transition(.opacity.animation(.easeOut(duration: 0.18).delay(0.05)))
            }
        }
        .frame(width: size.width + shoulder * 2, height: size.height, alignment: .top)
        .clipShape(shape)
        // Màn ngoài không có đảo ở đây: thu lại thì mờ hẳn đi, không để lại notch ảo.
        .opacity(open ? 1 : 0)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .environment(\.locale, Locale(identifier: "vi_VN"))
        .preferredColorScheme(.dark)
    }
}
