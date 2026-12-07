# NotchFlow

Dynamic Island cho MacBook có notch. Nhẹ, chạy cục bộ, giao diện tiếng Việt.

## Yêu cầu

- macOS 13 trở lên, máy Apple Silicon.
- Command Line Tools: `xcode-select --install` (không cần Xcode).

## Dùng

```bash
bash scripts/dev.sh run       # build, đóng gói và chạy thử
bash scripts/dev.sh install   # chép vào /Applications rồi mở
bash scripts/dev.sh stop      # tắt app
bash scripts/dev.sh commit "nội dung"   # commit chỉ mang tên bạn, không ghi công AI
bash scripts/dev.sh audit     # kiểm tra lịch sử có dấu vết AI không
```

Chuột phải vào notch để thu gọn hoặc thoát.

Lần đầu dùng chuyển cửa sổ, chạy một lần `bash scripts/make-cert.sh` rồi build lại, để macOS nhớ quyền qua các lần build.

## Chuyển cửa sổ (⌥Tab)

Giữ ⌥ rồi bấm Tab: lưới cửa sổ ở Space hiện tại, có ảnh xem trước. Nhả ⌥ để chuyển.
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
- Tự ẩn khi app đang dùng ở chế độ toàn màn hình.

Quy tắc phát triển, cấu trúc và lộ trình: xem [AGENTS.md](AGENTS.md).
