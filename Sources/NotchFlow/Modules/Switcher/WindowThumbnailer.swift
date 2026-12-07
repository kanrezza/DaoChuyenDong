import AppKit
import ScreenCaptureKit

/// Chụp ảnh nhỏ của cửa sổ bằng ScreenCaptureKit, CHỈ lúc bảng chuyển cửa sổ đang mở.
/// Giữ tối đa `limit` ảnh gần nhất (~0,3 MB mỗi ảnh) để lần mở sau hiện ngay
/// và để cửa sổ đã thu nhỏ vẫn có ảnh lần trước.
@MainActor
final class WindowThumbnailer {
    private var cache: [CGWindowID: CGImage] = [:]
    private var recent: [CGWindowID] = []
    private let limit = 24

    func cachedImages(for ids: [CGWindowID]) -> [CGWindowID: CGImage] {
        var result: [CGWindowID: CGImage] = [:]
        for id in ids {
            if let image = cache[id] {
                result[id] = image
            }
        }
        return result
    }

    /// Chụp lần lượt theo thứ tự `ids` (cửa sổ đang chọn trước), báo từng ảnh ngay khi xong.
    func capture(ids: [CGWindowID],
                 fitting size: CGSize,
                 onImage: @escaping (CGWindowID, CGImage) -> Void) async {
        guard #available(macOS 14.0, *), Permissions.screenRecording else { return }
        guard let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true) else {
            return
        }
        var byID: [CGWindowID: SCWindow] = [:]
        for window in content.windows {
            byID[window.windowID] = window
        }
        for id in ids {
            if Task.isCancelled { return }
            guard let window = byID[id] else { continue }
            let frame = window.frame
            guard frame.width > 1, frame.height > 1 else { continue }
            // Ảnh gấp đôi kích thước ô cho nét trên màn Retina, không lớn hơn thế.
            let scale = min(size.width * 2 / frame.width, size.height * 2 / frame.height, 1)
            let config = SCStreamConfiguration()
            config.width = max(2, Int(frame.width * scale))
            config.height = max(2, Int(frame.height * scale))
            config.showsCursor = false
            config.ignoreShadowsSingleWindow = true
            let filter = SCContentFilter(desktopIndependentWindow: window)
            guard let image = try? await SCScreenshotManager.captureImage(contentFilter: filter,
                                                                         configuration: config) else { continue }
            store(id, image)
            onImage(id, image)
        }
    }

    /// Cửa sổ đã thu nhỏ xuống Dock: chụp bằng PrivateCapture, từng cửa sổ, ngoài luồng chính.
    func captureMinimized(ids: [CGWindowID],
                          fitting size: CGSize,
                          onImage: @escaping (CGWindowID, CGImage) -> Void) async {
        guard Permissions.screenRecording, !ids.isEmpty else { return }
        _ = PrivateCapture.logStatusOnce
        guard PrivateCapture.isAvailable else { return }
        for id in ids {
            if Task.isCancelled { return }
            let image = await Task.detached(priority: .userInitiated) {
                PrivateCapture.capture(id, fitting: size)
            }.value
            guard let image else { continue }
            store(id, image)
            onImage(id, image)
        }
    }

    private func store(_ id: CGWindowID, _ image: CGImage) {
        cache[id] = image
        recent.removeAll { $0 == id }
        recent.append(id)
        while recent.count > limit {
            let oldest = recent.removeFirst()
            cache[oldest] = nil
        }
    }
}
