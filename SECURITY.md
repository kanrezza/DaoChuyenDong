# Bảo mật và quyền riêng tư

Trang này viết cho người muốn biết Đảo Chuyển Động làm gì trên máy mình trước khi cài. Mọi điều dưới đây đều
kiểm chứng được trong mã nguồn ở repo này, và phần lớn bạn tự kiểm tra được trên máy (xem [Tự kiểm tra](#tự-kiểm-tra)).

## Tóm tắt

- **Không kết nối mạng.** App không có dòng code nào gửi hay nhận dữ liệu qua mạng, không dùng thư viện bên thứ ba.
- **Không thu thập gì.** Không tài khoản, không thống kê, không gửi báo lỗi đi đâu.
- **Không ghi lại phím gõ, không lưu ảnh màn hình, không bật camera hay micro.**
- Mỗi quyền app xin đều có lý do cụ thể, và không cấp thì chỉ tính năng đó không chạy.
- Gỡ sạch được bằng 5 lệnh (xem [Gỡ sạch](#gỡ-sạch)).

## App không làm gì

| Điều bạn có thể lo | Thực tế |
|---|---|
| Gửi dữ liệu ra ngoài | Không có code mạng (không URLSession, socket hay thư viện mạng nào). Chặn mạng của app bằng LuLu hay Little Snitch thì app vẫn chạy y như cũ. |
| Ghi lại phím gõ | App có hai chỗ nghe bàn phím, đều không ghi lại gì: (1) chỉ các phím âm lượng và độ sáng, để hiện HUD; (2) chỉ trong lúc bảng ⌥Tab đang mở (vài giây), để các phím không lọt xuống app bên dưới, đóng bảng là tắt ngay. Phím chữ bạn gõ hằng ngày không đi qua app. |
| Chụp hay quay màn hình | Ảnh xem trước trong ⌥Tab chỉ chụp lúc bảng đang mở. App giữ vài ảnh gần nhất trong bộ nhớ cho lần mở sau nhanh hơn, và xoá hết khi bạn khoá máy hay màn hình ngủ; không bao giờ ghi ra ổ đĩa. |
| Bật camera, micro | Không. App chỉ hỏi macOS "camera/micro có đang được app nào dùng không" để hiện chấm xanh/cam, giống chấm của macOS. |
| Đọc file của bạn | Không đọc nội dung. Thư mục Tải về: chỉ xem tên file vừa tải xong. Màn hình nền / Tài liệu: chỉ lấy ảnh chụp màn hình vừa chụp để hiện trên notch. Ổ cắm ngoài: chỉ đọc tên ổ, dung lượng (như lệnh `df`) và chuẩn kết nối, không mở file nào trên ổ. |

## Quyền app xin

App chỉ xin quyền khi bạn dùng tới tính năng cần quyền đó.

| Quyền | Dùng để | App thấy được gì | Không cấp thì |
|---|---|---|---|
| Trợ năng | ⌥Tab chuyển cửa sổ, bắt phím âm lượng/độ sáng, đẩy cửa sổ sang màn khác | Danh sách cửa sổ (tên app, tiêu đề, vị trí) lúc bạn mở ⌥Tab | ⌥Tab không chạy, macOS tự hiện HUD của nó |
| Ghi màn hình | Ảnh xem trước và tiêu đề cửa sổ trong ⌥Tab | Hình các cửa sổ, chỉ lúc bảng ⌥Tab mở | Hiện biểu tượng app thay cho ảnh |
| Bluetooth | Tên và pin tai nghe khi kết nối | Tên, mức pin của tai nghe đang kết nối | Không báo tai nghe |
| Tải về, Màn hình nền, Tài liệu | Báo tải xong file, hiện ảnh vừa chụp | Tên file mới; ảnh chụp màn hình mới nhất | Không báo phần tương ứng |

Đổi ý lúc nào cũng được: **Cài đặt hệ thống → Quyền riêng tư & Bảo mật**, tắt Đảo Chuyển Động ở từng mục.

## Dữ liệu app lưu trên máy

Tất cả nằm trong máy bạn, không đi đâu khác:

- **Cài đặt** (bật/tắt tính năng, kích cỡ, Pomodoro…): trong `UserDefaults` của app (`local.daochuyendong.app`).
- **Thứ tự cửa sổ cho ⌥Tab**: chỉ là các con số mã cửa sổ, tự bỏ khi khởi động lại máy. Không lưu tiêu đề hay nội dung.
- **Kệ file**: đường dẫn các file bạn tự kéo vào kệ, ở `~/Library/Application Support/DaoChuyenDong/shelf.json`
  (chỉ tài khoản của bạn đọc được). App không chép file.
- **Log hệ thống** (xem được trong app Console): tên app, tên màn hình, trạng thái tính năng. Không ghi tiêu đề cửa sổ,
  tên bài hát hay tên file.

## Những thành phần đặc biệt

**Hàm riêng của macOS.** Để làm được như Dynamic Island, app dùng một số hàm Apple không công bố: chuyển cửa sổ
qua Space (SkyLight), đọc "Đang phát" (MediaRemote), độ sáng màn MacBook (DisplayServices), độ sáng màn ngoài qua cáp
(DDC). AltTab, MonitorControl hay các app notch khác cũng dùng những hàm này. Rủi ro là một bản macOS mới có thể làm
tính năng đó ngừng chạy, không phải rủi ro về dữ liệu.

**Trợ giúp "Đang phát" chạy trong `/usr/bin/perl`.** Từ macOS 15.4, chỉ chương trình của Apple mới đọc được bài đang
phát, nên app chạy một thư viện nhỏ của mình bên trong `perl` có sẵn của macOS (cách của dự án mã nguồn mở
mediaremote-adapter). Thư viện này chỉ đọc tên bài, nghệ sĩ, ảnh bìa, và chỉ nhận đúng 5 lệnh: phát, dừng, phát/dừng,
bài sau, bài trước. Trước khi chạy, app kiểm tra chữ ký của chính nó (có file nào trong app bị sửa thì phần Nhạc không
chạy), và chạy `perl` với môi trường sạch để chương trình khác không chen được code vào qua biến môi trường.

**Mở cùng macOS.** App không tự bật. Bạn muốn thì bật trong Cài đặt của app; app dùng cơ chế chính thức của Apple,
hiện trong **Cài đặt hệ thống → Cài đặt chung → Mục đăng nhập**, tắt ở đó cũng được.

**Đọc cảnh báo từ Spotless Mac.** Nếu máy có Spotless Mac, app đọc file cảnh báo của nó để hiện lên notch. App chỉ
hiện chữ (tối đa 160 ký tự, bỏ ký tự lạ), đọc tối đa 256 KB mỗi lần, và không làm theo bất cứ thứ gì ghi trong file.

## Chữ ký và cài đặt

- App được ký bằng chứng chỉ riêng của tác giả, **không phải** chứng chỉ nhà phát triển Apple trả phí, và chưa qua
  công chứng (notarize) của Apple. Vì vậy lần đầu mở, macOS cảnh báo "không xác minh được nhà phát triển". Đây là
  bình thường với app tự build, không có nghĩa app có hại; bạn mở bằng **Cài đặt hệ thống → Quyền riêng tư & Bảo mật
  → Vẫn mở**.
- App bật **hardened runtime** của macOS: chương trình khác không chèn được thư viện lạ vào app để mượn các quyền bạn
  đã cấp.
- Ai muốn chắc nhất thì tự build từ mã nguồn (README → Build từ mã nguồn), không cần tin file người khác gửi.

## Tự kiểm tra

**File gửi cho bạn có đúng là bản gốc không.** Người gửi chạy `bash scripts/dev.sh release` sẽ có kèm mã SHA-256.
Bạn chạy lệnh dưới và so với mã người gửi đưa, phải giống hệt:

```bash
shasum -a 256 ~/Downloads/DaoChuyenDong-*.zip
```

**Chữ ký của app còn nguyên:**

```bash
codesign --verify --deep --strict --verbose=2 /Applications/DaoChuyenDong.app
codesign -dv /Applications/DaoChuyenDong.app 2>&1 | grep -E "Authority|flags"
```

Dòng đầu phải báo `valid on disk` và `satisfies its Designated Requirement`. Dòng sau có `flags=0x10000(runtime)`.

**App không mở kết nối mạng nào** (lệnh không in ra gì là đúng):

```bash
lsof -i -a -c DaoChuyenDong
```

## Gỡ sạch

```bash
pkill -x DaoChuyenDong
rm -rf /Applications/DaoChuyenDong.app
rm -rf ~/Library/Application\ Support/DaoChuyenDong
defaults delete local.daochuyendong.app
tccutil reset All local.daochuyendong.app
```

Lệnh cuối xoá mọi quyền đã cấp cho app trong Quyền riêng tư & Bảo mật. Xoá app rồi thì mục đăng nhập không còn tác dụng; nếu vẫn thấy tên app trong **Cài đặt chung → Mục đăng nhập** thì gỡ nốt ở đó.

## Báo lỗi bảo mật

Thấy điều gì đáng lo, hãy mở một issue ở
[github.com/kanrezza/DaoChuyenDong/issues](https://github.com/kanrezza/DaoChuyenDong/issues).
