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
- Tự ẩn khi app đang dùng ở chế độ toàn màn hình.

Quy tắc phát triển, cấu trúc và lộ trình: xem [AGENTS.md](AGENTS.md).
