import CoreGraphics
import Darwin
import Foundation

/// Chụp cửa sổ đã thu nhỏ xuống Dock.
/// ScreenCaptureKit không chụp được cửa sổ đã thu nhỏ, nên dùng hàm riêng của macOS giống AltTab:
/// WindowServer vẫn giữ nội dung cuối cùng của cửa sổ (chính là hình Dock đang hiện).
/// Hàm được tìm lúc chạy, theo cả tên cũ (CGS…) lẫn tên mới trong SkyLight (SLS…). Bản macOS nào
/// không còn hàm này thì chỉ đơn giản là không có ảnh, app không lỗi. Vẫn cần quyền Ghi màn hình.
enum PrivateCapture {
    private typealias ConnectionFunction = @convention(c) () -> UInt32
    private typealias CaptureFunction = @convention(c) (UInt32, UnsafeMutablePointer<CGWindowID>, UInt32, UInt32) -> Unmanaged<CFArray>?

    private static let skyLight = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)
    private static let mainConnection: ConnectionFunction? = symbol(["CGSMainConnectionID", "SLSMainConnectionID"])
    private static let captureWindowList: CaptureFunction? = symbol(["CGSHWCaptureWindowList", "SLSHWCaptureWindowList"])

    static var isAvailable: Bool {
        mainConnection != nil && captureWindowList != nil
    }

    /// Ghi ra log một lần, để biết máy này có dùng được cách chụp này không.
    static let logStatusOnce: Void = {
        NSLog("NotchFlow: chụp cửa sổ thu nhỏ: %@",
              PrivateCapture.isAvailable ? "có hàm của hệ thống" : "KHÔNG tìm thấy hàm của hệ thống")
    }()

    /// Chụp một cửa sổ rồi thu nhỏ ảnh vừa với `size` (gấp đôi cho màn Retina).
    /// Chạy ngoài luồng chính để không làm khựng bảng.
    static func capture(_ windowID: CGWindowID, fitting size: CGSize) -> CGImage? {
        guard let mainConnection, let captureWindowList else { return nil }
        var id = windowID
        // Giống AltTab: bỏ vùng cắt chung (1 << 11), lấy độ phân giải tốt nhất (1 << 8) rồi tự thu nhỏ.
        let options: UInt32 = (1 << 11) | (1 << 8)
        guard let images = captureWindowList(mainConnection(), &id, 1, options)?.takeRetainedValue() as? [CGImage],
              let image = images.first else {
            NSLog("NotchFlow: hệ thống không trả ảnh cho cửa sổ thu nhỏ %u", windowID)
            return nil
        }
        guard let small = downscale(image, fitting: size) else {
            NSLog("NotchFlow: ảnh cửa sổ thu nhỏ %u bị trống, dùng icon thay thế", windowID)
            return nil
        }
        return small
    }

    // MARK: - Nội bộ

    /// Tìm theo thứ tự: trong các thư viện đã nạp (CoreGraphics chuyển tiếp tên CGS…), rồi trong SkyLight.
    private static func symbol<T>(_ names: [String]) -> T? {
        let loaded = UnsafeMutableRawPointer(bitPattern: -2) // RTLD_DEFAULT
        for name in names {
            if let pointer = dlsym(loaded, name) {
                return unsafeBitCast(pointer, to: T.self)
            }
            if let skyLight, let pointer = dlsym(skyLight, name) {
                return unsafeBitCast(pointer, to: T.self)
            }
        }
        return nil
    }

    /// Thu nhỏ ảnh; trả nil nếu ảnh trong suốt hoàn toàn (hệ thống không còn giữ nội dung).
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

        // Kiểm tra nhanh (lấy mẫu 1/4 số điểm ảnh): trong suốt hết, hoặc chỉ một màu trơn (đen/xám)
        // nghĩa là hệ thống không còn giữ nội dung thật (hay gặp với cửa sổ ở Space toàn màn hình khác).
        // Khi đó trả nil để giữ ảnh cũ đã chụp lúc cửa sổ còn hiện, thay vì hiện một khối trống.
        if let data = context.data {
            let count = context.bytesPerRow * height
            let bytes = data.bindMemory(to: UInt8.self, capacity: count)
            var opaque = 0
            var darkest = Int.max
            var brightest = Int.min
            var index = 0
            while index + 3 < count {
                if bytes[index + 3] != 0 {
                    opaque += 1
                    let sum = Int(bytes[index]) + Int(bytes[index + 1]) + Int(bytes[index + 2])
                    darkest = min(darkest, sum)
                    brightest = max(brightest, sum)
                }
                index += 16
            }
            if opaque == 0 || brightest - darkest < 24 {
                return nil
            }
        }
        return context.makeImage()
    }
}
