import AppKit
import ApplicationServices

/// Báo khi màn đang đặt Dynamic Island vào/ra khỏi một Space toàn màn hình (app toàn màn hình, YouTube toàn màn hình).
/// Chỉ kiểm tra khi đổi Space hoặc đổi app, không kiểm tra định kỳ.
@MainActor
final class FullscreenWatcher: NSObject {
    var onChange: ((Bool) -> Void)?
    private(set) var isFullscreen = false
    private var checkTask: Task<Void, Never>?

    func start() {
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(self, selector: #selector(somethingChanged),
                           name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        center.addObserver(self, selector: #selector(somethingChanged),
                           name: NSWorkspace.didActivateApplicationNotification, object: nil)
        evaluate()
    }

    /// Island vừa chuyển sang màn khác: đo lại xem màn mới có app nào đang toàn màn hình không.
    func recheck() {
        somethingChanged()
    }

    @objc private func somethingChanged() {
        // Chờ macOS chuyển Space xong rồi mới đo.
        checkTask?.cancel()
        checkTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled else { return }
            self?.evaluate()
        }
    }

    private func evaluate() {
        let full = Self.targetScreenIsFullscreen()
        guard full != isFullscreen else { return }
        isFullscreen = full
        NSLog("NotchFlow: màn đặt island %@ toàn màn hình", full ? "đang" : "hết")
        onChange?(full)
    }

    /// Màn đang đặt Dynamic Island có đang ở Space toàn màn hình không.
    /// Hỏi thẳng WindowServer loại Space hiện tại của màn đó (cách yabai dùng). Cách đo khung cửa sổ cũ
    /// nhầm cửa sổ phóng to kín màn (khi menu bar tự ẩn) thành toàn màn hình, nên chỉ dùng khi không hỏi được.
    static func targetScreenIsFullscreen() -> Bool {
        guard let target = NotchGeometry.targetScreen() else { return false }
        if let answer = FullscreenSpace.isFullscreen(target) {
            return answer
        }
        return frontmostAppIsFullscreen()
    }

    /// App đang dùng có cửa sổ phủ kín đúng màn đang đặt Dynamic Island không.
    /// Có hai màn thì phải so cả vị trí: app toàn màn hình ở màn kia không được làm ẩn island ở màn này.
    /// Chỉ đọc khung cửa sổ (không đọc tên hay nội dung), nên không cần quyền Ghi màn hình.
    static func frontmostAppIsFullscreen() -> Bool {
        guard let app = NSWorkspace.shared.frontmostApplication,
              let target = NotchGeometry.targetScreen() else { return false }
        let pid = app.processIdentifier
        let screenSize = target.frame.size
        let screenOrigin = target.cgFrame.origin
        guard let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                       kCGNullWindowID) as? [[String: Any]] else { return false }
        for info in windows {
            guard let owner = info[kCGWindowOwnerPID as String] as? pid_t, owner == pid,
                  let layer = info[kCGWindowLayer as String] as? Int, layer == 0,
                  let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDict as CFDictionary) else { continue }
            if bounds.width >= screenSize.width - 1, bounds.height >= screenSize.height - 1,
               abs(bounds.minX - screenOrigin.x) < 2, abs(bounds.minY - screenOrigin.y) < 2 {
                return true
            }
        }
        return false
    }
}

/// Loại Space hiện tại của một màn, qua hàm riêng của WindowServer (SkyLight), tìm lúc chạy.
private enum FullscreenSpace {
    private typealias ConnectionFunction = @convention(c) () -> Int32
    private typealias CurrentSpaceFunction = @convention(c) (Int32, CFString) -> UInt64
    private typealias SpaceTypeFunction = @convention(c) (Int32, UInt64) -> Int32

    private static let skyLight = ["/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight"]
    private static let connection: ConnectionFunction? =
        DynamicSymbol.load(["SLSMainConnectionID", "CGSMainConnectionID"], libraries: skyLight)
    private static let currentSpace: CurrentSpaceFunction? =
        DynamicSymbol.load(["SLSManagedDisplayGetCurrentSpace", "CGSManagedDisplayGetCurrentSpace"], libraries: skyLight)
    private static let spaceType: SpaceTypeFunction? =
        DynamicSymbol.load(["SLSSpaceGetType", "CGSSpaceGetType"], libraries: skyLight)

    /// Loại Space 4 = toàn màn hình (0 = Space thường).
    private static let fullscreenType: Int32 = 4

    /// nil: không biết (bản macOS thiếu hàm, hoặc "Màn hình có Spaces riêng" đang tắt nên màn không có Space riêng).
    @MainActor
    static func isFullscreen(_ screen: NSScreen) -> Bool? {
        guard let connection, let currentSpace, let spaceType, let displayID = screen.displayID,
              let uuid = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue(),
              let uuidString = CFUUIDCreateString(nil, uuid) else { return nil }
        let cid = connection()
        let space = currentSpace(cid, uuidString)
        guard space != 0 else { return nil }
        return spaceType(cid, space) == fullscreenType
    }
}
