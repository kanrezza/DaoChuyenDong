import CoreGraphics
import Observation

/// Hệ số kích cỡ island hiện tại (Cài đặt → Kích cỡ: 1 / 1,12 / 1,25). AppSettings cập nhật.
///
/// Dùng @Observable để SwiftUI tự biết view nào phụ thuộc Kích cỡ: view nào gọi sc() trong body
/// là đã "đọc" factor, nên khi factor đổi thì đúng những view đó được vẽ lại — trong cùng một
/// chuyển động (withAnimation ở Cài đặt), khung, khoảng cách, bo góc co giãn mượt.
/// Không dựng lại cả island bằng .id(): dựng lại thì không có chuyển động, chỉ nhảy cỡ (giật).
@Observable
final class IslandScaleStore: @unchecked Sendable {
    static let shared = IslandScaleStore()
    var factor: CGFloat = 1
}

/// Một con số kích thước (cỡ chữ, khung, khoảng cách, bo góc) nhân theo Kích cỡ.
/// Island được vẽ lại thật ở cỡ lớn nên chữ và biểu tượng vẫn nét — khác với phóng to cả khối
/// bằng scaleEffect (macOS kéo giãn ảnh đã vẽ, bị nhoè).
func sc(_ value: CGFloat) -> CGFloat {
    value * IslandScaleStore.shared.factor
}
