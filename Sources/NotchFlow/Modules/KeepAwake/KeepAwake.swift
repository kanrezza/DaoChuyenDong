import Foundation
import IOKit.pwr_mgt

/// Giữ máy và màn hình không ngủ (thay Amphetamine) bằng một "assertion" của macOS.
/// Tắt app là macOS tự huỷ assertion, nên không bao giờ bị kẹt ở trạng thái thức.
@MainActor
final class KeepAwake: ObservableObject {
    struct Option: Equatable {
        let minutes: Int?
        let label: String
    }

    static let options: [Option] = [
        Option(minutes: 30, label: "30 phút"),
        Option(minutes: 60, label: "1 giờ"),
        Option(minutes: 120, label: "2 giờ"),
        Option(minutes: nil, label: "Đến khi tắt"),
    ]

    @Published private(set) var isActive = false
    /// Thời điểm tự tắt; nil nghĩa là giữ đến khi người dùng tắt.
    @Published private(set) var until: Date?
    @Published private(set) var optionIndex = 1

    /// Gọi khi tự tắt vì pin yếu.
    var onLowBattery: (() -> Void)?

    private var assertion: IOPMAssertionID = 0
    private var watch: Task<Void, Never>?

    var option: Option { Self.options[optionIndex] }

    func toggle() {
        if isActive {
            disable()
        } else {
            enable()
        }
    }

    /// Chọn thời lượng từ menu: chọn là bật luôn, tính từ bây giờ.
    func selectOption(_ index: Int) {
        guard Self.options.indices.contains(index) else { return }
        optionIndex = index
        enable()
    }

    /// Đổi thời lượng; nếu đang bật thì tính lại từ bây giờ.
    func cycleOption() {
        optionIndex = (optionIndex + 1) % Self.options.count
        if isActive {
            enable()
        }
    }

    func enable() {
        releaseAssertion()
        var id: IOPMAssertionID = 0
        let result = IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                                                 IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                                 "NotchFlow: giữ máy thức" as CFString,
                                                 &id)
        guard result == kIOReturnSuccess else {
            NSLog("NotchFlow: không bật được giữ máy thức (lỗi \(result)).")
            return
        }
        assertion = id
        isActive = true
        until = option.minutes.map { Date().addingTimeInterval(TimeInterval($0 * 60)) }
        startWatch()
    }

    func disable() {
        watch?.cancel()
        watch = nil
        releaseAssertion()
        isActive = false
        until = nil
    }

    private func releaseAssertion() {
        if assertion != 0 {
            IOPMAssertionRelease(assertion)
            assertion = 0
        }
    }

    /// Chỉ chạy khi đang bật: thức dậy lúc hết hạn, hoặc 5 phút một lần để xem pin.
    private func startWatch() {
        watch?.cancel()
        watch = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self, self.isActive else { return }
                var wait: TimeInterval = 300
                if let until = self.until {
                    wait = min(wait, max(0, until.timeIntervalSinceNow))
                }
                try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
                if Task.isCancelled { return }
                if let until = self.until, Date() >= until {
                    self.disable()
                    return
                }
                if let battery = MacHealthSampler.battery(), !battery.pluggedIn, battery.percent <= 20 {
                    self.disable()
                    self.onLowBattery?()
                    return
                }
            }
        }
    }
}
