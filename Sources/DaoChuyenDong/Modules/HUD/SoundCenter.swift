import CoreAudio
import Foundation

struct AudioOutput: Equatable {
    let name: String
    let symbol: String
}

/// Âm lượng cho tab Điều khiển. Chỉ đọc lại khi mở tab hoặc khi bấm phím âm lượng,
/// không chạy nền.
@MainActor
final class SoundCenter: ObservableObject {
    @Published private(set) var volume: Float = 0
    @Published private(set) var muted = false
    @Published private(set) var adjustable = false
    @Published private(set) var output: AudioOutput?

    func refresh() {
        guard let device = AudioVolume.defaultOutputDevice() else {
            output = nil
            adjustable = false
            return
        }
        output = AudioOutput(name: AudioVolume.name(of: device) ?? "Thiết bị phát",
                             symbol: AudioVolume.symbol(of: device))
        adjustable = AudioVolume.isAdjustable
        volume = AudioVolume.volume()
        muted = AudioVolume.isMuted()
    }

    /// Kéo thanh âm lượng: đang tắt tiếng mà kéo lên thì bật tiếng lại, như macOS.
    func set(_ level: Float) {
        guard adjustable else { return }
        let level = min(max(level, 0), 1)
        if muted, level > 0 {
            AudioVolume.setMuted(false)
            muted = false
        }
        AudioVolume.setVolume(level)
        volume = level
    }

    /// Phím âm lượng vừa đổi giá trị: cập nhật thanh nếu tab đang mở.
    func update(level: Float, muted: Bool) {
        volume = level
        self.muted = muted
    }
}
