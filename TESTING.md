# Kiểm tra trước khi gửi app

Hai bước, làm theo thứ tự:

1. **Tự động:** `bash scripts/check.sh`. Script biên dịch lại từ đầu, cài app, kiểm tra chữ ký, mạng, quyền,
   các hàm hệ thống, CPU/RAM, báo cáo sập, rồi in tổng kết. Phải ra **0 lỗi** mới làm tiếp. Kết quả lưu ở
   `build/check-result.txt`.
2. **Thử tay:** các kịch bản dưới đây, vì chúng cần bàn phím, chuột và nhiều app thật. Đánh dấu `[x]` khi đúng.
   Sai ở đâu thì ghi lại bước làm và gửi kèm `build/check-result.txt`.

Chuẩn bị: mở sẵn vài app có nhiều cửa sổ (Finder 2 cửa sổ, Brave hoặc Chrome 2 cửa sổ, TextEdit), một app đang
toàn màn hình (Brave xem YouTube toàn màn hình), và một app đang thu nhỏ xuống Dock.

## ⌥Tab

- [ ] Bấm nhanh ⌥Tab rồi nhả: về đúng cửa sổ vừa dùng trước đó. Bấm lại lần nữa: quay về cửa sổ ban đầu.
- [ ] Giữ ⌥, bấm Tab nhiều lần: bảng hiện, ô chọn đi lần lượt; thứ tự là cửa sổ dùng gần nhất đứng đầu.
- [ ] Giữ ⌥, bấm ⇧Tab và các phím mũi tên: ô chọn đi lùi, đi ngang, lên xuống.
- [ ] Đang ở Brave **toàn màn hình**, ⌥Tab sang một app khác (ví dụ ChatGPT): màn hình chuyển hẳn sang app đó.
      Bấm Esc hay gõ chữ đều vào đúng app đang thấy.
- [ ] Từ app khác ⌥Tab về Brave toàn màn hình: màn hình trượt về Space của Brave.
- [ ] Hai cửa sổ của **cùng một app** ở hai Space khác nhau: ⌥Tab qua lại giữa chúng được.
- [ ] Cửa sổ đang thu nhỏ: chọn nó trong bảng thì cửa sổ bung ra và lên trước.
- [ ] App đang ẩn (⌘H): chọn cửa sổ của nó thì app hiện lại.
- [ ] Trong bảng, giữ ⌥ rồi bấm **W**: cửa sổ đó đóng, app vẫn chạy. Bấm **Q**: app đó thoát. Bấm **M**: thu nhỏ.
- [ ] Bấm chuột vào nút **Đóng** / **Thoát** trên ô: giống W / Q. Ô đang chọn không bị nhảy sang ô khác.
- [ ] Đang gõ dở trong một ô chat, mở bảng ⌥Tab rồi bấm vài chữ cái: ô chat không có thêm ký tự nào (kể cả "ß", "å").
- [ ] Bấm Esc trong bảng: bảng đóng, không chuyển đi đâu.
- [ ] Không cấp quyền Ghi màn hình: bảng vẫn chạy, hiện biểu tượng app thay ảnh.

## Đảo và HUD

- [ ] Rê chuột vào notch: đảo nở ra; rời chuột: thu lại. Bấm vào: mở hẳn, có các tab Chính, Kệ file, Điều khiển.
- [ ] Bấm phím âm lượng, tắt tiếng, độ sáng: HUD hiện dưới notch, HUD của macOS không hiện.
- [ ] Đổi Kích cỡ trong Cài đặt (Vừa / Lớn / Rất lớn): đảo co giãn mượt, chữ vẫn nét.
- [ ] App toàn màn hình trên MacBook: đảo vẫn ở notch; bấm phím âm lượng vẫn thấy HUD.
- [ ] Tắt từng công tắc trong Cài đặt → Tính năng: phần đó dừng hẳn (ví dụ tắt HUD phím thì macOS hiện HUD của nó).

## Nhiều màn hình (cắm màn ngoài)

- [ ] Ưu tiên màn ngoài bật: cắm cáp thì đảo sang màn ngoài, rút cáp thì về MacBook.
- [ ] HUD theo màn: chuột ở màn không có đảo, bấm phím âm lượng, HUD hiện ở mép trên màn đó.
- [ ] Đảo theo màn: chuột sang màn khác và dừng một chút, đảo dời theo.
- [ ] Độ sáng từng màn: phím độ sáng chỉ chỉnh màn đang có chuột. Tắt công tắc này thì chỉnh mọi màn.
- [ ] Tab Điều khiển: mỗi màn ngoài có thanh độ sáng và chọn độ phân giải riêng.
- [ ] ⌥Tab màn này: bảng chỉ hiện cửa sổ ở màn đang có chuột.
- [ ] ⌥Tab đẩy màn: trong bảng, giữ ⌥ bấm **S**, cửa sổ đang chọn sang màn kia (đang lấp đầy thì sang vẫn lấp đầy).
- [ ] Màn ngoài có app toàn màn hình: đảo ẩn lúc thu gọn, không che video; HUD vẫn hiện.

## Nhạc

- [ ] Phát nhạc trên Spotify hoặc Apple Music: đảo hiện bìa đĩa và sóng nhạc; nút phát/dừng, bài trước/sau chạy đúng.
- [ ] YouTube trong Brave/Chrome: hiện đúng tên và ảnh của tab đang phát. Đổi sang tab khác đang phát: ảnh đổi theo,
      không giữ ảnh của tab cũ.
- [ ] Kéo thanh thời gian: nhạc tua tới đúng chỗ.

## Thông báo

- [ ] Cắm sạc: hai cánh dài ra báo % pin. Pin xuống 20% và 10%: có cảnh báo.
- [ ] Kết nối tai nghe Bluetooth (AirPods): hiện tên và pin.
- [ ] Tải xong một file trong Tải về: có thông báo, bấm mở được file.
- [ ] Chụp màn hình: hiện ảnh vừa chụp, kéo được ảnh sang app khác.
- [ ] Quay màn hình (⌘⇧5): đảo báo đang quay, có nút Dừng.
- [ ] Mở FaceTime hay Zoom: chấm xanh (camera) / cam (micro) hiện ở đảo.
- [ ] Cắm ổ BIWIN: đảo báo "Đã nhận BIWIN", chuẩn kết nối và dung lượng trống. So chuẩn kết nối với
      **Thông tin hệ thống → USB** (hoặc Thunderbolt/USB4): phải khớp tốc độ ở đó. Bấm vào thông báo: Finder mở ổ.
- [ ] Cắm SSD qua cáp USB 2.0 (hay hub cũ): đảo báo màu cam "đang chạy chậm".
- [ ] Tháo ổ (Eject): đảo báo "Đã tháo". Mở file .dmg: không có thông báo ổ cắm ngoài.

## Tiện ích khác

- [ ] Giữ máy thức: bật thì máy không ngủ, tắt thì về bình thường.
- [ ] Pomodoro: bắt đầu, tạm dừng, hết giờ thì có thông báo.
- [ ] Kéo file vào notch: vào Kệ file; kéo ra được; tắt app mở lại vẫn còn.

## Cài trên máy khác (máy bạn bè)

Làm trên một tài khoản macOS khác hoặc máy khác, dùng file từ `bash scripts/dev.sh release`:

- [ ] So mã SHA-256 của file zip với mã script in ra (xem SECURITY.md → Tự kiểm tra).
- [ ] Giải nén, kéo vào Ứng dụng, mở: macOS cảnh báo, mở được qua Quyền riêng tư & Bảo mật → Vẫn mở.
- [ ] App hỏi quyền Trợ năng khi dùng ⌥Tab lần đầu; cấp xong ⌥Tab chạy ngay, không cần mở lại app.
- [ ] App không tự bật Mở cùng macOS.
- [ ] Gỡ sạch theo SECURITY.md → Gỡ sạch: không còn gì trong Quyền riêng tư & Bảo mật và Mục đăng nhập.
