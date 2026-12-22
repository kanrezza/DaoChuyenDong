import AppKit

/// Kích thước và vị trí notch, đo từ macOS lúc chạy (không ghi cứng con số).
struct NotchGeometry {
    /// Kích thước notch thật, đơn vị điểm. Màn không có notch thì là "notch ảo": rộng theo
    /// Cài đặt → Kích cỡ (tính mỗi lần đọc nên co giãn cùng chuyển động đổi cỡ), cao bằng menu bar.
    var notchSize: CGSize {
        hasNotch ? measuredSize : CGSize(width: sc(measuredSize.width), height: measuredSize.height)
    }
    /// Notch thật: đo từ macOS. Notch ảo: rộng gốc 170 (cỡ Vừa), cao bằng menu bar.
    private let measuredSize: CGSize
    /// Toạ độ x của tâm notch (toạ độ màn hình).
    let centerX: CGFloat
    /// Mép trên của màn hình (toạ độ màn hình, gốc ở góc dưới trái).
    let topY: CGFloat
    let hasNotch: Bool

    @MainActor
    init(screen: NSScreen) {
        topY = screen.frame.maxY
        if let rect = screen.notchRect {
            measuredSize = rect.size
            centerX = rect.midX
            hasNotch = true
        } else {
            // Màn ngoài: vẽ một "notch ảo" cao bằng menu bar, ở giữa mép trên.
            let menuBar = screen.frame.maxY - screen.visibleFrame.maxY
            // Cao luôn bằng menu bar cho khớp mép; rộng nhân Kích cỡ ở notchSize.
            measuredSize = CGSize(width: 170, height: menuBar > 0 ? min(max(menuBar, 22), 32) : 24)
            centerX = screen.frame.midX
            hasNotch = false
        }
    }

    /// Màn đảo đang theo khi bật "Đảo theo màn" (Cài đặt → Nhiều màn). Bộ điều khiển đảo đặt giá trị này khi chuột
    /// đã dừng ở một màn khác, rồi mới dời đảo; đọc ở đây để mọi phần (đo toàn màn hình…) cùng thấy một màn.
    @MainActor static var followedDisplayID: CGDirectDisplayID?

    /// Màn để đặt Dynamic Island, theo Cài đặt:
    /// - "Đảo theo màn" bật: màn chuột vừa dừng lại (followedDisplayID);
    /// - "Ưu tiên màn ngoài" bật: có màn ngoài thì dùng màn ngoài (cắm cáp là tự chuyển sang, rút là về MacBook);
    /// - tắt: luôn ở màn tích hợp có notch.
    /// Gập máy dùng màn ngoài (không còn màn tích hợp) thì dĩ nhiên dùng màn ngoài.
    @MainActor
    static func targetScreen() -> NSScreen? {
        let screens = NSScreen.screens
        if AppSettings.shared.islandFollowsMouse, let id = followedDisplayID,
           let followed = screens.first(where: { $0.displayID == id }) {
            return followed
        }
        let builtIn = screens.first(where: { $0.isBuiltIn })
        let externals = screens.filter { !$0.isBuiltIn }
        // Nhiều màn ngoài: lấy màn chính (có menu bar theo Cài đặt màn hình) nếu là màn ngoài, không thì màn lớn nhất.
        let external = externals.first(where: { $0 == screens.first })
            ?? externals.max(by: { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height })
        if AppSettings.shared.preferExternalScreen {
            return external ?? builtIn ?? screens.first
        }
        return builtIn ?? external ?? screens.first
    }
}

extension NSScreen {
    /// Màn đang có con trỏ chuột.
    @MainActor static var withMouse: NSScreen? {
        let mouse = NSEvent.mouseLocation
        return screens.first { NSMouseInRect(mouse, $0.frame, false) }
    }

    var displayID: CGDirectDisplayID? {
        deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
    }

    /// Màn tích hợp của MacBook (không phải màn cắm ngoài).
    var isBuiltIn: Bool {
        guard let displayID else { return false }
        return CGDisplayIsBuiltin(displayID) != 0
    }

    /// Khung màn hình theo toạ độ của CGWindowList (gốc ở góc trên trái màn chính, trục y đi xuống).
    var cgFrame: CGRect {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? frame.height
        return CGRect(x: frame.minX, y: primaryHeight - frame.maxY, width: frame.width, height: frame.height)
    }

    /// Vùng dùng được (trừ menu bar, Dock) theo toạ độ của CGWindowList / Accessibility.
    var cgVisibleFrame: CGRect {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? frame.height
        return CGRect(x: visibleFrame.minX, y: primaryHeight - visibleFrame.maxY,
                      width: visibleFrame.width, height: visibleFrame.height)
    }

    /// Vùng notch thật theo toạ độ màn hình; nil nếu màn này không có notch.
    /// Chiều cao lấy từ safeAreaInsets, chiều rộng là phần còn lại giữa hai vùng trống hai bên notch.
    var notchRect: CGRect? {
        let top = safeAreaInsets.top
        guard top > 0,
              let left = auxiliaryTopLeftArea,
              let right = auxiliaryTopRightArea else { return nil }
        let width = frame.width - left.width - right.width
        guard width > 0 else { return nil }
        return CGRect(x: frame.minX + left.width, y: frame.maxY - top, width: width, height: top)
    }
}
