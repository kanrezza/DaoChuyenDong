import Foundation

/// Đo sức khỏe máy, CHỈ khi island đang mở (xem nhanh hoặc mở rộng).
/// Island thu gọn là dừng hẳn, không còn gì chạy nền.
@MainActor
final class MacHealthMonitor: ObservableObject {
    @Published private(set) var snapshot: MacHealthSnapshot?

    private var sampler = MacHealthSampler()
    private var loop: Task<Void, Never>?

    /// Gọi nhiều lần cũng không sao.
    func start() {
        guard loop == nil else { return }
        sampler.resetCPU()
        snapshot = sampler.sample()
        loop = Task { @MainActor [weak self] in
            // Lần đo thứ hai đến sớm để có số CPU gần như ngay lập tức, sau đó 2 giây một lần.
            var delay: UInt64 = 500_000_000
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: delay)
                if Task.isCancelled { return }
                guard let self else { return }
                self.snapshot = self.sampler.sample()
                delay = 2_000_000_000
            }
        }
    }

    func stop() {
        loop?.cancel()
        loop = nil
    }
}
