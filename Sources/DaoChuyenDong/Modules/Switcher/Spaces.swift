import AppKit

/// Cửa sổ ở Space khác (kể cả app đang toàn màn hình, vì mỗi app toàn màn hình là một Space riêng).
///
/// Accessibility chỉ trả cửa sổ ở Space hiện tại, nên phải dùng hàm riêng của WindowServer (SkyLight),
/// giống AltTab và yabai:
/// - biết một cửa sổ có thuộc Space nào không (để loại cửa sổ ẩn mà app giữ sẵn trong bộ nhớ);
/// - đưa đúng cửa sổ đó lên trước, macOS tự chuyển sang Space của nó.
/// Hàm được tìm lúc chạy; bản macOS nào không còn thì ⌥Tab quay về chỉ thấy Space hiện tại, app không lỗi.
enum SpaceSupport {
    private typealias ConnectionFunction = @convention(c) () -> UInt32
    private typealias CopySpacesFunction = @convention(c) (UInt32, Int32, CFArray) -> Unmanaged<CFArray>?
    private typealias SetFrontFunction = @convention(c) (UnsafeMutablePointer<ProcessSerialNumber>, UInt32, UInt32) -> Int32
    private typealias PostEventFunction = @convention(c) (UnsafeMutablePointer<ProcessSerialNumber>, UnsafeMutablePointer<UInt8>) -> Int32
    private typealias ProcessForPIDFunction = @convention(c) (pid_t, UnsafeMutablePointer<ProcessSerialNumber>) -> OSStatus

    private static let skyLight = ["/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight"]
    private static let mainConnection: ConnectionFunction? =
        DynamicSymbol.load(["SLSMainConnectionID", "CGSMainConnectionID"], libraries: skyLight)
    private static let copySpaces: CopySpacesFunction? =
        DynamicSymbol.load(["SLSCopySpacesForWindows", "CGSCopySpacesForWindows"], libraries: skyLight)
    private static let setFrontProcess: SetFrontFunction? =
        DynamicSymbol.load(["_SLPSSetFrontProcessWithOptions"], libraries: skyLight)
    private static let postEventRecord: PostEventFunction? =
        DynamicSymbol.load(["SLPSPostEventRecordTo"], libraries: skyLight)
    private static let processForPID: ProcessForPIDFunction? =
        DynamicSymbol.load(["GetProcessForPID"])

    /// Liệt kê được cửa sổ ở Space khác không.
    static var canListOtherSpaces: Bool {
        mainConnection != nil && copySpaces != nil
    }

    /// Cửa sổ có nằm trong một Space nào không (Space thường hoặc Space toàn màn hình).
    /// Cửa sổ ẩn mà app chỉ giữ trong bộ nhớ thì không thuộc Space nào.
    static func isOnSomeSpace(_ windowID: CGWindowID) -> Bool {
        guard let mainConnection, let copySpaces else { return false }
        let ids = [NSNumber(value: windowID)] as CFArray
        // 0x7: mọi loại Space (hiện tại, khác, toàn màn hình).
        guard let spaces = copySpaces(mainConnection(), 0x7, ids)?.takeRetainedValue() else { return false }
        return CFArrayGetCount(spaces) > 0
    }

    /// Đưa đúng cửa sổ này lên trước, kể cả khi nó ở Space khác: macOS chuyển sang Space đó.
    /// Trả false nếu bản macOS này không có các hàm cần dùng (khi đó gọi activate() của app thay thế).
    ///
    /// makeKey: gửi thêm hai bản ghi sự kiện chuột (bấm xuống / nhả) vào cửa sổ để ép nó thành cửa sổ chính, cách
    /// yabai/AltTab dùng. Trên macOS 26, cửa sổ đang lấp đầy màn hình (kéo lên mép trên) bị bấm là tự thu về kích thước
    /// cũ, và hai bản ghi này có thể bị tính như một cú bấm. Vì vậy chỉ dùng làm dự phòng khi cách thường chưa đưa được cửa sổ lên.
    @discardableResult
    static func focus(windowID: CGWindowID, pid: pid_t, makeKey: Bool) -> Bool {
        guard let setFrontProcess, let postEventRecord, let processForPID else { return false }
        var psn = ProcessSerialNumber(highLongOfPSN: 0, lowLongOfPSN: 0)
        guard processForPID(pid, &psn) == OSStatus(noErr) else { return false }
        // 0x200: thao tác do người dùng (kCPSUserGenerated).
        _ = setFrontProcess(&psn, windowID, 0x200)
        guard makeKey else { return true }
        // Làm cửa sổ thành cửa sổ chính của app: hai bản ghi sự kiện theo đúng bố cục yabai/AltTab dùng.
        var id = windowID
        for phase: UInt8 in [0x01, 0x02] {
            var bytes = [UInt8](repeating: 0, count: 0xf8)
            bytes[0x04] = 0xf8
            bytes[0x08] = phase
            bytes[0x3a] = 0x10
            withUnsafeBytes(of: &id) { raw in
                for (offset, byte) in raw.enumerated() {
                    bytes[0x3c + offset] = byte
                }
            }
            for offset in 0x20..<0x30 {
                bytes[offset] = 0xff
            }
            _ = postEventRecord(&psn, &bytes)
        }
        return true
    }

    /// Đưa chính Đảo Chuyển Động lên trước trong tích tắc (không đưa cửa sổ nào lên). Dùng trước khi kích hoạt lại
    /// một app đang ở trước mặt: macOS không chuyển Space khi kích hoạt lại app đang active, nhưng có chuyển khi
    /// đổi từ app khác sang.
    static func focusSelf() {
        guard let setFrontProcess, let processForPID else { return }
        var psn = ProcessSerialNumber(highLongOfPSN: 0, lowLongOfPSN: 0)
        guard processForPID(ProcessInfo.processInfo.processIdentifier, &psn) == OSStatus(noErr) else { return }
        // 0x400: kCPSNoWindows, chỉ đổi app đang dùng, không đưa cửa sổ nào lên.
        _ = setFrontProcess(&psn, 0, 0x400)
    }

    /// Cho chế độ tự kiểm tra: từng hàm SkyLight ⌥Tab cần có trên bản macOS này không.
    static var symbolStatus: [(name: String, available: Bool)] {
        [("SLSMainConnectionID", mainConnection != nil),
         ("SLSCopySpacesForWindows", copySpaces != nil),
         ("_SLPSSetFrontProcessWithOptions", setFrontProcess != nil),
         ("SLPSPostEventRecordTo", postEventRecord != nil),
         ("GetProcessForPID", processForPID != nil)]
    }

    /// Ghi ra log một lần, để biết máy này dùng được cách nào.
    static let logStatusOnce: Void = {
        NSLog("⌥Tab cửa sổ ở Space khác: liệt kê %@, chuyển tới %@",
              canListOtherSpaces ? "được" : "KHÔNG được",
              (setFrontProcess != nil && postEventRecord != nil && processForPID != nil) ? "được" : "KHÔNG được (dùng activate)")
    }()
}
