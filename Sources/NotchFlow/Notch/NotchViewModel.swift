import SwiftUI

enum NotchState: Equatable {
    /// Chỉ còn notch, không đo gì, không chạy gì.
    case closed
    /// Rê chuột vào: xem nhanh.
    case peek
    /// Bấm vào: mở rộng đầy đủ.
    case open

    var rank: Int {
        switch self {
        case .closed: return 0
        case .peek: return 1
        case .open: return 2
        }
    }
}

@MainActor
final class NotchViewModel: ObservableObject {
    @Published private(set) var state: NotchState = .closed
    @Published var geometry: NotchGeometry

    /// Sức khỏe máy: chỉ đo khi island đang mở.
    let health = MacHealthMonitor()

    /// Gọi SAU khi trạng thái đổi (controller cập nhật vùng nhận chuột).
    var onStateChanged: ((NotchState) -> Void)?

    private var pending: Task<Void, Never>?
    private var hovering = false

    /// Thời gian chờ trước khi mở xem nhanh (tránh mở nhầm khi chuột lướt qua).
    private let hoverDelay = 0.08
    /// Thời gian chờ trước khi thu lại sau khi chuột rời đi.
    private let leaveDelay = 0.3

    init(geometry: NotchGeometry) {
        self.geometry = geometry
    }

    // MARK: - Kích thước theo trạng thái

    /// Kích thước phần thân đen, chưa tính hai vai.
    func bodySize(for state: NotchState) -> CGSize {
        let n = geometry.notchSize
        switch state {
        case .closed:
            return n
        case .peek:
            return CGSize(width: max(n.width + 250, 440), height: n.height + 52)
        case .open:
            return CGSize(width: max(n.width + 510, 700), height: n.height + 196)
        }
    }

    func topRadius(for state: NotchState) -> CGFloat {
        state == .closed ? 6 : 14
    }

    func bottomRadius(for state: NotchState) -> CGFloat {
        switch state {
        case .closed: return 10
        case .peek: return 22
        case .open: return 34
        }
    }

    /// Cửa sổ giữ cố định ở kích thước lớn nhất (cộng chỗ cho hiệu ứng lò xo vượt đà),
    /// để không phải đổi khung cửa sổ trong lúc hiệu ứng chạy.
    var windowSize: CGSize {
        let open = bodySize(for: .open)
        return CGSize(width: open.width + topRadius(for: .open) * 2 + 60,
                      height: open.height + 30)
    }

    /// Vùng nhận chuột của island ở trạng thái đang có, theo toạ độ màn hình.
    func hotZone(for state: NotchState) -> CGRect {
        let size = bodySize(for: state)
        let pad: CGFloat = state == .closed ? 2 : 6
        return CGRect(x: geometry.centerX - size.width / 2 - pad,
                      y: geometry.topY - size.height - pad,
                      width: size.width + pad * 2,
                      height: size.height + pad + 2)
    }

    // MARK: - Chuột

    func mouseEntered() {
        hovering = true
        pending?.cancel()
        guard state == .closed else { return }
        schedule(after: hoverDelay) { [weak self] in
            guard let self, self.hovering else { return }
            self.set(.peek)
        }
    }

    func mouseExited() {
        hovering = false
        schedule(after: leaveDelay) { [weak self] in
            guard let self, !self.hovering else { return }
            self.set(.closed)
        }
    }

    func tapped() {
        pending?.cancel()
        if state != .open {
            set(.open)
        }
    }

    /// Thu lại ngay, không hiệu ứng (khi vào toàn màn hình, đổi màn hình…).
    func forceClose() {
        pending?.cancel()
        hovering = false
        set(.closed, animated: false)
    }

    // MARK: - Nội bộ

    private func schedule(after seconds: Double, _ action: @escaping @MainActor () -> Void) {
        pending?.cancel()
        pending = Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            if Task.isCancelled { return }
            action()
        }
    }

    private func set(_ newState: NotchState, animated: Bool = true) {
        guard newState != state else { return }
        if animated {
            // Nở ra: lò xo hơi nảy như Dynamic Island. Thu lại: nhanh, gọn, không nảy.
            let growing = newState.rank > state.rank
            let animation: Animation = growing
                ? .spring(response: 0.42, dampingFraction: 0.76)
                : .spring(response: 0.3, dampingFraction: 0.92)
            withAnimation(animation) {
                state = newState
            }
        } else {
            state = newState
        }
        if newState == .closed {
            health.stop()
        } else {
            health.start()
        }
        onStateChanged?(newState)
    }
}
