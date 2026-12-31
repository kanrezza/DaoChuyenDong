<div align="center">

<img src="Support/AppIcon.png" width="128" alt="Biểu tượng Đảo Chuyển Động">

# Đảo Chuyển Động

**Dynamic Island cho macOS: nhẹ, chạy hoàn toàn trên máy, giao diện tiếng Việt.**

*A lightweight, local-first Dynamic Island for the MacBook notch and external displays.*

![macOS 14+](https://img.shields.io/badge/macOS-14%2B-000000?logo=apple&logoColor=white)
![Swift 5.10](https://img.shields.io/badge/Swift-5.10-F05138?logo=swift&logoColor=white)
![Apple Silicon](https://img.shields.io/badge/Apple%20Silicon-arm64-555555)
![Dung lượng](https://img.shields.io/badge/app-~2.6%20MB-2ea44f)

</div>

Đảo Chuyển Động biến vùng notch của MacBook thành một "hòn đảo" sống động như Dynamic Island trên iPhone:
nhạc đang phát, HUD âm lượng và độ sáng, chuyển cửa sổ ⌥Tab, Pomodoro, giữ máy thức, báo pin, tai nghe,
tải xong file… Một app khoảng 2,6 MB thay cho nhiều tiện ích riêng lẻ, và gần như không tốn CPU khi thu gọn.

## Mục lục

- [Tính năng](#tính-năng)
- [Yêu cầu](#yêu-cầu)
- [Cài đặt](#cài-đặt)
- [Sử dụng](#sử-dụng)
- [Quyền hệ thống](#quyền-hệ-thống)
- [Quyền riêng tư](#quyền-riêng-tư)
- [Dùng cùng Spotless Mac](#dùng-cùng-spotless-mac)
- [Kiến trúc](#kiến-trúc)
- [Phát triển](#phát-triển)
- [Lưu ý về API riêng của macOS](#lưu-ý-về-api-riêng-của-macos)
- [Ghi nhận](#ghi-nhận)

## Tính năng

### Trên notch

| Tính năng | Mô tả |
|---|---|
| **Nhạc đang phát** | Bìa đĩa và sóng nhạc ở hai cánh khi thu gọn. Mở ra có tên bài, tiến trình, phát/dừng, bài trước/sau. Chạy với Apple Music, Spotify, YouTube trên trình duyệt… |
| **HUD âm lượng, độ sáng** | Thanh gọn ngay dưới notch thay HUD của macOS. Phím độ sáng chỉnh cả màn ngoài. Giữ ⇧⌥ khi bấm để chỉnh từng bước nhỏ. |
| **Sức khỏe máy** | Rê chuột vào notch để xem CPU, RAM, pin, SSD trống. Chỉ đo khi island đang mở. |
| **Pomodoro** | Tập trung 15–50 phút, nghỉ 5–15 phút. Thời gian còn lại hiện ở cánh trái. |
| **Giữ máy thức** | 30 phút, 1 giờ, 2 giờ hoặc đến khi tắt. Tự tắt khi pin dưới 20%. |
| **Kệ file** | Kéo file vào notch để giữ tạm, kéo ra thả vào app khác. Chỉ lưu đường dẫn, không sao chép file. |
| **Tab Điều khiển** | Độ sáng từng màn, độ phân giải, tần số quét, âm lượng và thiết bị phát âm thanh. |

### Thông báo kiểu Dynamic Island

- **Cắm sạc:** notch nở ra kèm % pin.
- **Pin yếu** 20% / 10% khi chưa cắm sạc: hai cánh chuyển đỏ.
- **AirPods / tai nghe Bluetooth** kết nối: tên và % pin.
- **Tải xong file** trong thư mục Tải về, và **ảnh vừa chụp màn hình**: kéo ra app khác được, có nút Chép.
- **Đang quay màn hình:** chấm đỏ, thời gian quay và nút Dừng.
- **Camera / micro đang bật:** chấm báo kèm tên app đang dùng.
- **Cắm ổ ngoài** (SSD, USB, thẻ nhớ): tên ổ, chuẩn kết nối thật (USB 10 Gb/s, Thunderbolt…) và dung lượng trống.
  SSD mà chỉ chạy USB 2.0 thì nhắc đổi cáp hoặc cổng.
- **Cảnh báo từ [Spotless Mac](https://github.com/kanrezza/Spotless_mac)** (tuỳ chọn): tiến trình bị kẹt, máy nóng,
  thiếu RAM, ổ sắp đầy… hiện ngay trên notch.

### Chuyển cửa sổ ⌥Tab

- Lưới cửa sổ có ảnh xem trước, xếp theo lần dùng gần nhất.
- Thấy cả cửa sổ ở Space khác, app đang toàn màn hình và cửa sổ đã thu nhỏ. Chọn là macOS tự sang đúng Space.
- Bấm nhanh ⌥Tab rồi nhả: về ngay cửa sổ vừa dùng trước đó.

### Màn ngoài và tuỳ biến

- **Ưu tiên màn ngoài:** cắm màn là cả island chuyển sang (vẽ notch ảo), rút cáp thì về lại MacBook.
- **Kích cỡ** Vừa / Lớn / Rất lớn: island được vẽ lại thật ở cỡ mới nên chữ vẫn nét.
- **Toàn màn hình:** trên MacBook island vẫn nằm ở notch; trên màn ngoài thì ẩn khi thu gọn, HUD và thông báo vẫn hiện.
- Bật/tắt từng phần trong Cài đặt. Phần nào tắt thì dừng hẳn, không chạy ngầm.

## Yêu cầu

- macOS 14 Sonoma trở lên. Phát triển và dùng hằng ngày trên macOS 26, MacBook Air M2.
- Máy Apple Silicon. Màn có notch là đẹp nhất; màn không có notch dùng notch ảo.
- Command Line Tools: `xcode-select --install`. Không cần Xcode.

## Cài đặt

### Cài bản dựng sẵn

Không cần build hay cài công cụ gì:

1. Tải file `DaoChuyenDong-x.y.z.zip` ở mục [Releases](https://github.com/kanrezza/DaoChuyenDong/releases)
   (hoặc file được gửi cho bạn), giải nén rồi kéo `DaoChuyenDong.app` vào thư mục **Ứng dụng**.
2. Mở app. App không phát hành qua App Store nên lần đầu macOS sẽ chặn: vào **Cài đặt hệ thống →
   Quyền riêng tư & Bảo mật**, kéo xuống dưới, bấm **Vẫn mở** rồi xác nhận.
3. Cấp quyền khi app hỏi: **Trợ năng** cho ⌥Tab và phím âm lượng/độ sáng, **Ghi màn hình** cho ảnh xem trước
   (xem [Quyền hệ thống](#quyền-hệ-thống)).

Có bản mới thì tải về và thay app cũ, quyền đã cấp vẫn được giữ.

### Build từ mã nguồn

```bash
git clone https://github.com/kanrezza/DaoChuyenDong.git
cd DaoChuyenDong
bash scripts/make-cert.sh   # một lần: chứng chỉ ký cục bộ, để macOS nhớ quyền qua các lần build
bash scripts/dev.sh run     # build, cài vào /Applications rồi mở
```

Muốn app tự mở khi bật máy: bật **Mở cùng macOS** trong Cài đặt của app (app không tự bật).

Đóng gói bản dựng sẵn để gửi người khác: `bash scripts/dev.sh release` (ra file `build/DaoChuyenDong-<phiên bản>.zip`).

Kiểm tra toàn diện trước khi gửi: `bash scripts/check.sh`, rồi thử tay theo [TESTING.md](TESTING.md).

Nếu đang dùng AltTab, Amphetamine, BetterDisplay hay MonitorControl, nên tắt các app này: chúng cũng giành ⌥Tab và phím độ sáng.

## Sử dụng

| Thao tác | Kết quả |
|---|---|
| Rê chuột vào notch | Xem nhanh sức khỏe máy, nhạc đang phát |
| Bấm vào notch | Mở rộng: tab Chính, Kệ file, Điều khiển |
| Nút ⚙︎ | Cài đặt |
| Chuột phải vào notch | Pomodoro, giữ máy thức, mở cùng macOS, thoát |
| Kéo file vào notch | Thả lên Kệ file |

Trong bảng ⌥Tab (vẫn giữ ⌥):

| Phím | Tác dụng |
|---|---|
| Tab / ⇧Tab, ← → ↑ ↓ | Đổi ô |
| Nhả ⌥ hoặc Return | Chuyển tới cửa sổ đang chọn |
| W | Đóng cửa sổ |
| M | Thu nhỏ cửa sổ |
| Q | Thoát app |
| Esc | Huỷ |

## Quyền hệ thống

App chỉ xin quyền khi bạn dùng tới tính năng cần quyền đó.

| Quyền | Dùng cho | Không cấp thì |
|---|---|---|
| Trợ năng | ⌥Tab, bắt phím âm lượng/độ sáng, nhận nút Dừng khi quay màn hình | ⌥Tab không chạy, macOS hiện HUD của nó |
| Ghi màn hình | Ảnh xem trước và tên cửa sổ trong ⌥Tab | Hiện icon app thay cho ảnh |
| Bluetooth | Tên và pin tai nghe | Không báo tai nghe |
| Tải về, Màn hình nền, Tài liệu | Báo tải xong file, ảnh vừa chụp | Không báo phần tương ứng |

## Quyền riêng tư

- Không kết nối mạng, không thu thập hay gửi bất kỳ dữ liệu nào ra ngoài.
- Thư mục Tải về: chỉ đọc tên file, không đọc nội dung. Ảnh chụp màn hình: chỉ đọc ảnh vừa chụp.
- Cài đặt lưu trong `UserDefaults`, kệ file lưu đường dẫn trong `~/Library/Application Support/DaoChuyenDong`.
- Chi tiết từng quyền, dữ liệu lưu ở đâu, cách tự kiểm tra và gỡ sạch: xem [SECURITY.md](SECURITY.md).

## Dùng cùng Spotless Mac

[Spotless Mac](https://github.com/kanrezza/Spotless_mac) (cùng tác giả) là công cụ dọn dung lượng và theo dõi sức khỏe
máy cho macOS. Hai app chạy độc lập; khi dùng chung:

- Bật **Theo dõi nền** trong Spotless: cảnh báo của nó (tiến trình bị kẹt, máy nóng, thiếu RAM, ổ sắp đầy…) hiện trên
  notch. Đảo Chuyển Động chỉ đọc `~/Library/Application Support/DonMac/watch.jsonl` khi file có dòng mới, không đọc định kỳ.
- Bấm ô **Máy** ở tab Chính để mở Spotless xem chi tiết. Chưa cài Spotless thì mở Giám sát hoạt động.
- RAM được tính cùng một công thức nên hai app hiện cùng con số.

Không cài Spotless thì mọi tính năng khác vẫn chạy bình thường. Tắt hẳn phần này trong Cài đặt → Spotless.

## Kiến trúc

Swift + SwiftUI cho giao diện, AppKit cho cửa sổ nổi trên notch, build bằng Swift Package Manager.

```
Sources/
  DaoChuyenDong/
    App/        điểm vào, AppDelegate
    Notch/      cửa sổ notch: đo notch, chọn màn, hình dáng, trạng thái, giao diện island
    System/     Cài đặt, phím tắt, quyền, toàn màn hình, mở cùng macOS, log
    Modules/    mỗi tính năng một thư mục: Music, HUD, Display, Switcher, Devices,
                Pomodoro, KeepAwake, Shelf, MacHealth, Settings
  DaoChuyenDongMedia/
                trợ giúp "Đang phát" (Objective-C), được /usr/bin/perl nạp lúc chạy
Support/        Info.plist
scripts/        build, cài đặt, ký app, giữ lịch sử commit gọn
```

Nguyên tắc chính: khi island thu gọn thì không có timer hay vòng hỏi nào chạy, CPU gần 0%.
Mỗi tính năng tự dừng hẳn khi bị tắt trong Cài đặt.

## Phát triển

| Lệnh | Việc |
|---|---|
| `bash scripts/dev.sh build` | Build Debug để kiểm tra lỗi biên dịch |
| `bash scripts/dev.sh run` | Build Release, cài vào `/Applications` rồi mở |
| `bash scripts/dev.sh try` | Build rồi mở thẳng bản trong thư mục `build/`, không cài |
| `bash scripts/dev.sh stop` | Tắt app |
| `bash scripts/dev.sh clean` | Xoá thư mục build |

Xem log trực tiếp:

```bash
log stream --style compact --predicate 'subsystem == "local.daochuyendong.app"'
```

Quy tắc phát triển chi tiết, cấu trúc từng phần và checklist kiểm thử: [AGENTS.md](AGENTS.md).

## Lưu ý về API riêng của macOS

Một số tính năng dùng hàm không công khai của macOS:

- **MediaRemote** cho nhạc đang phát. Từ macOS 15.4 chỉ tiến trình của Apple đọc được, nên app chạy một trợ giúp
  nhỏ bên trong `/usr/bin/perl`.
- **SkyLight** cho cửa sổ ở Space khác và nhận biết toàn màn hình.
- **DisplayServices / IOAVService** cho độ sáng màn tích hợp và màn ngoài (DDC).
- **Accessibility riêng** (`_AXUIElementGetWindow`, `_AXUIElementCreateWithRemoteToken`) cho ⌥Tab.

Tất cả được tìm lúc chạy: bản macOS nào thiếu hàm thì tính năng đó tự tắt, app không bị lỗi.
Vì vậy app không thể lên Mac App Store, và có thể cần cập nhật sau các bản macOS lớn.

## Ghi nhận

Một số kỹ thuật học từ các dự án mã nguồn mở:

- [AltTab](https://github.com/lwouis/alt-tab-macos): chuyển cửa sổ qua các Space.
- [yabai](https://github.com/koekeishiya/yabai): làm việc với SkyLight.
- [mediaremote-adapter](https://github.com/ungive/mediaremote-adapter): đọc MediaRemote qua perl trên macOS mới.
