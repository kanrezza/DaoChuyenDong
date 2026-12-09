#pragma once

/// Trợ giúp "Đang phát" của Đảo Chuyển Động.
///
/// Thư viện này KHÔNG được Đảo Chuyển Động liên kết trực tiếp. Đảo Chuyển Động chạy /usr/bin/perl,
/// perl nạp thư viện này rồi gọi hàm dưới đây. Lý do: từ macOS 15.4, MediaRemote chỉ trả
/// thông tin "Đang phát" cho tiến trình của Apple, và /usr/bin/perl là một tiến trình như vậy.
///
/// Giao tiếp:
/// - stdout: mỗi dòng một JSON khi bài/trạng thái đổi, ví dụ
///   {"playing":true,"title":"…","artist":"…","album":"…","duration":215.3,
///    "elapsed":84.2,"timestamp":1765090000.1,"rate":1,"bundle":"com.spotify.client","art":"<base64>"}
///   "art" chỉ có khi bìa đĩa đổi (null: bài mới không có bìa). Không có gì đang phát: {"none":true}
/// - stdin: "cmd N" (0 phát, 1 dừng, 2 phát/dừng, 4 bài tiếp, 5 bài trước), "seek GIÂY", "refresh".
///   stdin đóng (Đảo Chuyển Động thoát) thì trợ giúp tự thoát.
///
/// Hàm không bao giờ trả về.
__attribute__((visibility("default")))
void daochuyendong_media_run(void);
