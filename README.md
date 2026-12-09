# Đảo Chuyển Động

Dynamic Island cho MacBook có notch (và cả màn ngoài). Nhẹ, chạy hoàn toàn trên máy, giao diện tiếng Việt.
Thay được AltTab, Amphetamine và phần lớn BetterDisplay. Trước đây tên NotchFlow.

## Yêu cầu

- macOS 14 trở lên, máy Apple Silicon.
- Command Line Tools: `xcode-select --install` (không cần Xcode).

## Dùng

```bash
bash scripts/dev.sh run       # build, đóng gói, cài vào /Applications rồi mở
bash scripts/dev.sh try       # build rồi mở thẳng bản trong thư mục build, không cài
bash scripts/dev.sh stop      # tắt app
bash scripts/dev.sh commit "nội dung"   # commit chỉ mang tên bạn, không ghi công AI
bash scripts/dev.sh audit     # kiểm tra lịch sử có dấu vết AI không
```

Chuột phải vào notch để thu gọn hoặc thoát.

Lần đầu dùng chuyển cửa sổ, chạy một lần `bash scripts/make-cert.sh` rồi build lại, để macOS nhớ quyền qua các lần build.

## Chuyển cửa sổ (⌥Tab)

Giữ ⌥ rồi bấm Tab: lưới cửa sổ xếp theo lần dùng gần nhất, có ảnh xem trước, thấy cả cửa sổ ở Space khác và app
đang toàn màn hình. Nhả ⌥ để chuyển (macOS tự sang đúng Space). Bấm nhanh ⌥Tab là về cửa sổ vừa dùng trước đó.
Trong bảng (vẫn giữ ⌥): Tab / ⇧Tab / mũi tên đổi ô, W đóng cửa sổ, M thu nhỏ, Q thoát app, Esc huỷ, Return chọn.

Cần quyền **Trợ năng** (đưa đúng cửa sổ lên trước) và **Ghi màn hình** (ảnh xem trước).
Không có quyền Ghi màn hình thì bảng vẫn chạy, chỉ hiện icon thay cho ảnh.
Nhớ tắt AltTab khi dùng, vì hai app cùng giành ⌥Tab.

## Hiện có

- Cửa sổ đè đúng lên notch, đo kích thước notch lúc chạy.
- Rê chuột vào: xem nhanh CPU, RAM, pin, SSD trống. Bấm: mở rộng (vòng sức khỏe máy, pin). Rời chuột: thu lại.
- Số liệu chỉ được đo khi island đang mở; thu gọn là dừng hẳn.
- Pomodoro (25/5/15 phút): khi chạy, cánh trái notch hiện thời gian còn lại; hết giờ thì notch báo và kêu một tiếng.
- Giữ máy thức (thay Amphetamine): 30 phút, 1 giờ, 2 giờ hoặc đến khi tắt; cánh phải hiện cốc cà phê; tự tắt khi pin dưới 20%.
- Chuột phải vào notch: bật nhanh Pomodoro, giữ máy thức.
- Kệ file: kéo file vào notch để giữ tạm, kéo ra để thả vào app khác. Chỉ lưu đường dẫn, không sao chép file.
- HUD: phím âm lượng / độ sáng hiện thanh ngay dưới notch thay HUD của macOS. Phím độ sáng chỉnh cả màn ngoài.
- Tab Màn hình: độ sáng từng màn (màn ngoài qua DDC, không được thì làm tối bằng phần mềm), độ phân giải, tần số quét.
  Nhớ tắt BetterDisplay / MonitorControl khi dùng, vì các app này cũng bắt phím độ sáng.
- Cảnh báo từ Spotless Mac (khi bật Theo dõi nền trong Spotless): máy kẹt, nóng, thiếu RAM, ổ sắp đầy… hiện trên notch.
- Nhạc đang phát (Apple Music, Spotify, YouTube trên trình duyệt…): bìa đĩa và sóng nhạc ở hai cánh, điều khiển khi mở.
- Cắm sạc, pin yếu 20% / 10%, AirPods kết nối (kèm % pin), tải xong file, ảnh vừa chụp màn hình, đang quay màn hình,
  chấm báo camera / micro đang bật.
- Cài đặt (nút ⚙︎): bật/tắt từng phần, mở cùng macOS, ưu tiên màn ngoài (cắm màn là island chuyển sang), kích cỡ.
- Toàn màn hình: trên MacBook island vẫn ở notch; trên màn ngoài thì ẩn lúc thu gọn, HUD và thông báo vẫn hiện.

Quy tắc phát triển, cấu trúc và lộ trình: xem [AGENTS.md](AGENTS.md).
