import CoreGraphics
import Darwin

/// Chụp cửa sổ đã thu nhỏ xuống Dock.
/// ScreenCaptureKit không chụp được cửa sổ đã thu nhỏ, nên dùng hàm riêng của macOS (SkyLight)
/// giống AltTab: WindowServer vẫn giữ nội dung cuối cùng của cửa sổ đó.
/// Hàm được tìm lúc chạy (dlopen/dlsym): nếu bản macOS nào không còn hàm này thì chỉ đơn giản là không có ảnh,
/// app không lỗi. Vẫn cần quyền Ghi màn hình.
enum PrivateCapture {
    private typealias ConnectionFunction = @convention(c) () -> UInt32
    private typealias CaptureFunction = @convention(c) (UInt32, UnsafeMutablePointer<CGWindowID>, UInt32, UInt32) -> Unmanaged<CFArray>?

    private static let handle = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)
    private static let mainConnection: ConnectionFunction? = symbol("CGSMainConnectionID")
    private static let captureWindowList: CaptureFunction? = symbol("CGSHWCaptureWindowList")

    static var isAvailable: Bool {
        mainConnection != nil && captureWindowList != nil
    }

    /// Chụp một cửa sổ rồi thu nhỏ ảnh vừa với `size` (gấp đôi cho màn Retina).
    /// Chạy ngoài luồng chính để không làm khựng bảng.
    static func capture(_ windowID: CGWindowID, fitting size: CGSize) -> CGImage? {
        guard let mainConnection, let captureWindowList else { return nil }
        var id = windowID
        // Bỏ vùng cắt chung (1 << 11), lấy độ phân giải danh nghĩa 1x (1 << 9) cho nhẹ.
        let options: UInt32 = (1 << 11) | (1 << 9)
        guard let images = captureWindowList(mainConnection(), &id, 1, options)?.takeRetainedValue() as? [CGImage],
              let image = images.first else { return nil }
        return downscale(image, fitting: size)
    }

    private static func symbol<T>(_ name: String) -> T? {
        guard let handle, let pointer = dlsym(handle, name) else { return nil }
        return unsafeBitCast(pointer, to: T.self)
    }

    private static func downscale(_ image: CGImage, fitting size: CGSize) -> CGImage? {
        let scale = min(size.width * 2 / CGFloat(image.width), size.height * 2 / CGFloat(image.height), 1)
        let width = max(2, Int(CGFloat(image.width) * scale))
        let height = max(2, Int(CGFloat(image.height) * scale))
        guard let context = CGContext(data: nil,
                                      width: width,
                                      height: height,
                                      bitsPerComponent: 8,
                                      bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }
}
