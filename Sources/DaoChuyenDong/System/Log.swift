import Foundation
import os

private let appLog = Logger(subsystem: "local.daochuyendong.app", category: "app")

/// Thay NSLog của Foundation trong cả app: macOS mới giấu nội dung NSLog thành "<private>", nên ghi qua
/// Logger và để nội dung công khai (chỉ là thông báo chẩn đoán, không có dữ liệu cá nhân).
/// Xem log: `log stream --style compact --predicate 'subsystem == "local.daochuyendong.app"'`.
/// Hàm cùng tên trong module này được dùng thay cho bản của Foundation ở mọi chỗ gọi NSLog.
func NSLog(_ format: String, _ args: CVarArg...) {
    let message = args.isEmpty ? format : String(format: format, arguments: args)
    appLog.log("\(message, privacy: .public)")
}
