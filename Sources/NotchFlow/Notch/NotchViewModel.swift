import SwiftUI

enum NotchState: Equatable {
    /// Chỉ còn notch, không đo gì, không chạy gì.
    case closed
    /// Rê chuột vào: xem nhanh.
    case peek
    /// Bấm vào: mở rộng đầy đủ.
    case open
}

@MainActor
final class NotchViewModel: ObservableObject {
    @Published private(set) var state: NotchState = .closed
    @Published var geometry: NotchGeometry

    /// Gọi TRƯỚC khi trạng thái đổi, để cửa sổ kịp nở to trước khi hiệu ứng chạy.
    var onStateChange: ((NotchState, NotchState) -> Void)?

    private var pending: Task<Void, Never>?
    private var hovering = false

    /// Thời gian chờ trước khi mở xem nhanh (tránh mở nhầm khi chuột lướt qua).
    private let hoverDelay = 0.12
    /// Thời gian chờ trước khi thu lại sau khi chuột rời đi.
    private let leaveDelay = 0.35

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
            return CGSize(width: max(n.width + 200, 400), height: n.height + 52)
        case .open:
            return CGSize(width: max(n.width + 430, 640), height: n.height + 196)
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

    /// Kích thước cửa sổ: thân + hai vai + chỗ cho bóng đổ (khi đang mở).
    func windowSize(for state: NotchState) -> CGSize {
        let body = bodySize(for: state)
        let margin: CGFloat = state == .closed ? 0 : 28
        return CGSize(width: body.width + topRadius(for: state) * 2 + margin * 2,
                      height: body.height + margin)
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
        let old = state
        onStateChange?(old, newState)
        if animated {
            withAnimation(.spring(response: 0.38, dampingFraction: 0.78)) {
                state = newState
            }
        } else {
            state = newState
        }
    }
}
