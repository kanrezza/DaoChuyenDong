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

## Hiện có

- Cửa sổ đè đúng lên notch, đo kích thước notch lúc chạy.
- Rê chuột vào: xem nhanh CPU, RAM, pin, SSD trống. Bấm: mở rộng (vòng sức khỏe máy, pin). Rời chuột: thu lại.
- Số liệu chỉ được đo khi island đang mở; thu gọn là dừng hẳn.
- Tự ẩn khi app đang dùng ở chế độ toàn màn hình.

Quy tắc phát triển, cấu trúc và lộ trình: xem [AGENTS.md](AGENTS.md).
