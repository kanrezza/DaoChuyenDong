import AppKit
import SwiftUI

/// Chứa giao diện SwiftUI. Bấm phát ăn ngay, không cần bấm lần đầu để "kích hoạt" cửa sổ.
final class FirstMouseHostingView: NSHostingView<NotchView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }
}
