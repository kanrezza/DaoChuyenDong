import AppKit

/// Pomodoro 25 / 5 / 15 phút, 4 phiên một vòng.
/// Không đếm từng giây: chỉ lưu thời điểm kết thúc và hẹn một lần gọi lại lúc hết giờ.
/// Giao diện tự đếm ngược bằng đồng hồ có sẵn của SwiftUI.
@MainActor
final class PomodoroTimer: ObservableObject {
    enum Phase: Equatable {
        case focus, shortBreak, longBreak

        var title: String {
            switch self {
            case .focus: return "Tập trung"
            case .shortBreak: return "Nghỉ ngắn"
            case .longBreak: return "Nghỉ dài"
            }
        }
    }

    @Published private(set) var phase: Phase = .focus
    /// Có giá trị khi đang chạy.
    @Published private(set) var endDate: Date?
    /// Có giá trị khi đang tạm dừng.
    @Published private(set) var pausedRemaining: TimeInterval?
    /// Số phiên tập trung đã xong trong vòng hiện tại.
    @Published private(set) var cycleCount = 0

    /// Đọc từ Cài đặt mỗi lần dùng: đổi trong Cài đặt là phiên sau áp dụng ngay.
    var focusMinutes: Int { AppSettings.shared.focusMinutes }
    var shortBreakMinutes: Int { AppSettings.shared.breakMinutes }
    let longBreakMinutes = 15
    let sessionsPerCycle = 4

    /// (giai đoạn vừa xong, giai đoạn tiếp theo)
    var onFinish: ((Phase, Phase) -> Void)?

    private var finishTask: Task<Void, Never>?

    var isRunning: Bool { endDate != nil }
    var isPaused: Bool { pausedRemaining != nil }
    var isActive: Bool { isRunning || isPaused }

    var sessionLabel: String {
        let number = phase == .focus ? cycleCount + 1 : cycleCount
        return "\(number)/\(sessionsPerCycle)"
    }

    func duration(of phase: Phase) -> TimeInterval {
        switch phase {
        case .focus: return TimeInterval(focusMinutes * 60)
        case .shortBreak: return TimeInterval(shortBreakMinutes * 60)
        case .longBreak: return TimeInterval(longBreakMinutes * 60)
        }
    }

    func remaining(at date: Date = Date()) -> TimeInterval {
        if let endDate {
            return max(0, endDate.timeIntervalSince(date))
        }
        if let pausedRemaining {
            return pausedRemaining
        }
        return duration(of: phase)
    }

    func progress(at date: Date = Date()) -> Double {
        let total = duration(of: phase)
        guard total > 0 else { return 0 }
        return min(1, max(0, 1 - remaining(at: date) / total))
    }

    // MARK: - Điều khiển

    func toggle() {
        if isRunning {
            pause()
        } else if isPaused {
            resume()
        } else {
            start()
        }
    }

    func start() {
        pausedRemaining = nil
        endDate = Date().addingTimeInterval(duration(of: phase))
        scheduleFinish()
    }

    func pause() {
        guard let endDate else { return }
        pausedRemaining = max(0, endDate.timeIntervalSinceNow)
        self.endDate = nil
        finishTask?.cancel()
    }

    func resume() {
        guard let pausedRemaining else { return }
        endDate = Date().addingTimeInterval(pausedRemaining)
        self.pausedRemaining = nil
        scheduleFinish()
    }

    /// Bỏ qua giai đoạn hiện tại (không tính là đã xong một phiên tập trung).
    func skip() {
        advance(countFocus: false)
    }

    func reset() {
        finishTask?.cancel()
        endDate = nil
        pausedRemaining = nil
        phase = .focus
        cycleCount = 0
    }

    // MARK: - Nội bộ

    private func scheduleFinish() {
        finishTask?.cancel()
        guard let endDate else { return }
        finishTask = Task { @MainActor [weak self] in
            let wait = max(0, endDate.timeIntervalSinceNow)
            try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.finished()
        }
    }

    private func finished() {
        NSSound(named: NSSound.Name("Glass"))?.play()
        let done = phase
        advance(countFocus: true)
        onFinish?(done, phase)
    }

    private func advance(countFocus: Bool) {
        finishTask?.cancel()
        endDate = nil
        pausedRemaining = nil
        switch phase {
        case .focus:
            if countFocus {
                cycleCount += 1
            }
            phase = cycleCount >= sessionsPerCycle ? .longBreak : .shortBreak
        case .shortBreak:
            phase = .focus
        case .longBreak:
            cycleCount = 0
            phase = .focus
        }
    }
}
