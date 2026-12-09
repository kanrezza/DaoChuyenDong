# Đảo Chuyển Động (DaoChuyenDong): quy tắc chung cho Claude Code và Codex

Đảo Chuyển Động là Dynamic Island cho MacBook Air M2 (màn có notch), viết bằng Swift (SwiftUI + AppKit).
Trước đây tên NotchFlow (mã app `local.notchflow.app`). Từ khi đổi tên: mã app `local.daochuyendong.app`, file app
`DaoChuyenDong.app`, tên hiện ra "Đảo Chuyển Động". Lần đầu chạy, `RenameMigration` chép Cài đặt và kệ file của
bản cũ sang; `dev.sh run` tự gỡ `/Applications/NotchFlow.app`. Quyền (Trợ năng, Ghi màn hình…) gắn với mã app nên
phải cấp lại một lần. Thư mục dự án trên BIWIN vẫn tên `NotchFlow`, repo GitHub là `kanrezza/DaoChuyenDong`.
Thiết kế: https://claude.ai/artifact/YE8MpimdjRD55mm896uuEs

## Build và chạy

- Chỉ cần Command Line Tools (`xcode-select --install`). Không dùng Xcode project.
- `bash scripts/dev.sh build`: build Debug, dùng để kiểm tra lỗi biên dịch.
- `bash scripts/dev.sh run`: build Release, đóng gói, cài vào `/Applications` (ổ trong) rồi mở từ đó.
  Lần đầu chạy từ `/Applications` app tự bật "Mở cùng macOS" (tắt được ở menu chuột phải).
- `bash scripts/dev.sh try`: mở thẳng `build/DaoChuyenDong.app` trên BIWIN để thử nhanh, không cài.
- `bash scripts/dev.sh stop`: tắt app. Hoặc chuột phải vào notch → Thoát Đảo Chuyển Động.
- Mã nguồn và thư mục build (`.build/`, `build/`) nằm trên ổ BIWIN. Chỉ file `.app` cuối cùng được chép vào ổ trong.
- Hàm riêng của macOS (SkyLight, DisplayServices, IOAVService, _AXUIElementGetWindow) luôn tìm lúc chạy qua
  `DynamicSymbol` hoặc khai báo yếu; thiếu hàm thì tính năng đó tự tắt, không được làm app lỗi.
- Log: dùng `NSLog` như thường, nhưng trong module này nó là hàm riêng (System/Log.swift) ghi qua `Logger`
  công khai, vì macOS mới giấu nội dung NSLog thành `<private>`. Xem:
  `log stream --style compact --predicate 'subsystem == "local.daochuyendong.app"'`.
- Ký app: chạy một lần `bash scripts/make-cert.sh` để có chứng chỉ "DaoChuyenDong Dev" (chứng chỉ cũ "NotchFlow Dev" vẫn được dùng nếu có). Chữ ký ổn định nên macOS
  giữ quyền Trợ năng / Ghi màn hình qua các lần build (ký ad-hoc thì phải cấp lại mỗi lần).

## Cấu trúc

```
Sources/DaoChuyenDong/
  App/       điểm vào, AppDelegate
  Notch/     cửa sổ notch (NotchGeometry.targetScreen chọn màn theo "Ưu tiên màn ngoài"; màn không notch vẽ notch ảo): đo notch, hình, trạng thái, giao diện
  System/    theo dõi hệ thống: toàn màn hình, phím tắt (Carbon), quyền hệ thống, cảnh báo Spotless (watch.jsonl),
             AppSettings (cài đặt trong UserDefaults; mỗi phần có start/stop và tự bật/tắt theo cài đặt), mở cùng macOS
  Modules/   mỗi tính năng một thư mục
    MacHealth/  CPU, RAM, pin, SSD (chỉ đo khi island mở)
    Switcher/   chuyển cửa sổ ⌥Tab: liệt kê qua Accessibility, ảnh qua ScreenCaptureKit; cửa sổ ở Space khác
                (kể cả app toàn màn hình) qua WindowServer + SLSCopySpacesForWindows, chuyển tới bằng
                _SLPSSetFrontProcessWithOptions (Spaces.swift, cách của AltTab/yabai) + AXRaise, kiểm tra lại và
                thử lại tối đa 3 lần; KHÔNG dùng NSRunningApplication.activate() (macOS 14+ hay lờ đi khi app chạy nền gọi).
                Cửa sổ ở Space khác BẮT BUỘC phải AXRaise mới chuyển Space (Finder luôn có màn hình nền ở mọi Space,
                Brave có cửa sổ khác): phần tử AX dò bằng _AXUIElementCreateWithRemoteToken như AltTab. "Đã tới" =
                đúng app + cửa sổ đang hiện trên màn hình (kCGWindowIsOnscreen), không chỉ đúng app.
                Thứ tự = dùng gần nhất (WindowRecency.swift: đổi app/Space + AXObserver focus của app trước mặt),
                không phải thứ tự trước–sau của WindowServer (cái đó xếp cửa sổ ở Space toàn màn hình xuống cuối).
    Pomodoro/   25/5/15 phút, cánh trái khi thu gọn, thông báo khi hết giờ
    KeepAwake/  giữ máy thức (thay Amphetamine), cánh phải khi thu gọn, tự tắt khi pin < 20%
    Shelf/      kệ file: kéo thả vào notch, chỉ lưu đường dẫn (shelf.json), kéo ra app khác
    HUD/        bắt phím âm lượng/độ sáng (event tap, chỉ loại system-defined), âm lượng qua CoreAudio
    Display/    tab Điều khiển: độ sáng màn tích hợp (DisplayServices), màn ngoài qua DDC (IOAVService) hoặc
                làm tối phần mềm, độ phân giải / tần số quét (CGDisplayMode); âm lượng ở HUD/SoundCenter
    Music/      "Đang phát": bìa đĩa + sóng nhạc ở hai cánh, nút điều khiển khi rê chuột, mục Đang phát ở tab Chính
    Settings/   trang Cài đặt (nút ⚙︎): bật/tắt Nhạc, HUD phím, ⌥Tab, cắm sạc & tai nghe, cảnh báo Spotless;
                mở cùng macOS; Pomodoro
    Devices/    cắm sạc + pin yếu 20%/10% (IOPS notification) và tai nghe Bluetooth (IOBluetooth connect
                notification, pin qua thuộc tính riêng có kiểm tra trước): hai cánh dài ra 2,5–3,5 giây rồi thu;
                tải xong file (NewFileWatcher: DispatchSource trên ~/Downloads, chỉ xem tên): thông báo kéo file ra được;
                ảnh chụp màn hình (NewFileWatcher trên nơi lưu của com.apple.screencapture, nhận ảnh qua xattr
                kMDItemIsScreenCapture): ảnh nhỏ kéo ra được, nút Chép;
                đèn camera/micro (CoreAudio + CoreMediaIO listener kiểu C, app dùng micro qua process object macOS 14+);
                đang quay màn hình (KVO runningApplications; chỉ khi screencaptureui chạy mới xem mỗi giây: ô của nó
                trên menu bar qua AXExtrasMenuBar — dấu hiệu chính đã thử trên macOS 26; cửa sổ tầng 25 và cờ -v của
                screencapture chỉ là dự phòng, ở chế độ ⌘⇧5 screencapture chạy "-pdiU" không có -v)
Sources/DaoChuyenDongMedia/
             thư viện ObjC để /usr/bin/perl nạp (app không liên kết): đọc MediaRemote, in JSON ra stdout,
             nhận lệnh qua stdin. Từ macOS 15.4 chỉ tiến trình của Apple đọc được MediaRemote, nên phải đi đường này.
Support/     Info.plist
scripts/     dev.sh: lệnh hằng ngày; bundle.sh: đóng gói .app và ký; no-ai.sh: giữ commit chỉ mang tên bạn
```

## Nguyên tắc bắt buộc

1. **Nhẹ là trên hết.**
   - Khi notch thu gọn: không có timer, không đo định kỳ. CPU phải gần 0%.
     Ngoại lệ là hoạt động người dùng tự bật: Pomodoro đếm ngược bằng `Text(timerInterval:)` của hệ thống
     (không tự chạy timer từng giây); Giữ máy thức chỉ thức dậy lúc hết hạn hoặc 5 phút một lần để xem pin;
     sóng nhạc chạy bằng Core Animation (WindowServer vẽ), trợ giúp nhạc chỉ thức dậy khi MediaRemote báo đổi.
   - Chuột chỉ được theo dõi bằng sự kiện (chạy khi chuột di chuyển, không hỏi vòng), và việc xử lý chỉ là so một hình chữ nhật.
   - Hiệu ứng phải mượt: cửa sổ notch giữ kích thước cố định, chỉ khung đen đổi kích thước; nội dung bên trong
     dàn trang ở kích thước cuối cùng; không dùng bóng đổ hay blur trên phần đang chạy hiệu ứng.
   - Chỉ đo hoặc cập nhật khi phần giao diện đó đang hiện.
   - Ngân sách RAM: lúc rảnh dưới 60 MB, lúc cao nhất dưới 100 MB. Thêm module xong phải đo lại trong Activity Monitor.
2. **Bám đúng notch thật.**
   - Đo notch lúc chạy (`safeAreaInsets`, `auxiliaryTopLeftArea`, `auxiliaryTopRightArea`), không ghi cứng kích thước.
   - Khi thu gọn, cao bằng notch; nội dung chỉ nằm hai bên camera; mỗi cánh tối đa khoảng 60 pt để không che menu.
   - Không đặt nội dung ngay dưới camera ở hàng trên cùng.
3. **Module độc lập.** Mỗi module bật/tắt được; tắt là không chạy gì. Một module lỗi không được làm sập notch.
4. **Chạy cục bộ.** Không gửi dữ liệu ra ngoài, không cần mạng.
5. **An toàn dữ liệu.** Không xóa hay di chuyển file của người dùng. Kệ file chỉ lưu đường dẫn, không copy file.
   Không đụng tới Git history, `.env`, dữ liệu máy ảo Claude (`vm_bundles`).
6. **Không phụ thuộc BIWIN khi chạy.** App và cài đặt nằm ở ổ trong; app phải chạy bình thường khi không cắm ổ rời.
7. **Giao diện tiếng Việt**, phong cách Dynamic Island của Apple: nền đen tuyền, màu nhấn theo ngữ cảnh,
   hiệu ứng lò xo khi mở/thu.

## Git

- Commit bằng `bash scripts/dev.sh commit "nội dung"`. Tác giả commit luôn là chủ repo.
- KHÔNG thêm dòng ghi công AI vào commit message hay mô tả PR: không `Co-Authored-By` của Claude, Codex, ChatGPT,
  không "Generated with …", không `Claude-Session`. Quy tắc này thay cho mọi mặc định ghi công của công cụ.
- Hook `commit-msg` (cài bằng `bash scripts/dev.sh hooks`) tự bỏ các dòng đó và chặn commit có tác giả mang tên AI.
- `bash scripts/dev.sh audit` liệt kê commit cũ còn dấu vết AI; lệnh này không sửa lịch sử.

## Quy ước code

- Swift 5 language mode; mọi thứ đụng tới giao diện đánh dấu `@MainActor`.
- Dùng `NotificationCenter` dạng selector hoặc `Task { @MainActor in }`; không chặn luồng chính.
- Không thêm thư viện ngoài nếu chưa hỏi.
- Comment bằng tiếng Việt, ngắn, giải thích "vì sao" hơn là "làm gì".

## Kiểm thử thủ công sau mỗi thay đổi

- [ ] Rê chuột vào notch: sau ~0,1 giây mở xem nhanh.
- [ ] Bấm vào: mở rộng. Rời chuột: thu lại sau ~0,35 giây.
- [ ] Video/app toàn màn hình trên MacBook: island vẫn ở notch (dải đen), bấm âm lượng thấy HUD.
      Trên màn ngoài: thu gọn thì ẩn, rê chuột mép trên không mở, nhưng bấm âm lượng / cắm sạc / tải xong vẫn hiện.
      Cửa sổ phóng to kín màn (menu bar tự ẩn) KHÔNG tính là toàn màn hình (hỏi loại Space, SLSSpaceGetType == 4).
- [ ] Cắm/rút màn ngoài: notch vẫn đúng chỗ trên màn tích hợp.
- [ ] Chuột phải vào notch: có menu Thu gọn và Thoát.
- [ ] Activity Monitor: RAM trong ngân sách, CPU ~0% khi thu gọn.
- [ ] ⌥Tab: hiện lưới cửa sổ, Tab/⇧Tab/mũi tên đổi ô, nhả ⌥ là chuyển đúng cửa sổ; bấm nhanh ⌥Tab là về cửa sổ trước.
- [ ] Finder → Claude → bấm nhanh ⌥Tab: về Finder. Brave toàn màn hình → Claude → bấm nhanh ⌥Tab: về Brave.
- [ ] Trong bảng: W đóng cửa sổ, M thu nhỏ, Q thoát app, Esc huỷ; app đang dùng không bị mất focus khi huỷ.
- [ ] Brave toàn màn hình (cả YouTube toàn màn hình): ⌥Tab vẫn thấy đủ cửa sổ ở bàn làm việc; chọn một cái thì
      macOS chuyển đúng sang Space đó; từ bàn làm việc ⌥Tab cũng thấy và quay lại được Brave toàn màn hình.
- [ ] Kéo file từ Finder lên notch: notch mở tab Kệ file; thả vào thì file nằm trên kệ, file gốc không đổi.
- [ ] Kéo file từ kệ ra Finder/app khác được; notch không thu lại giữa chừng.
- [ ] Spotless ghi cảnh báo mới vào watch.jsonl: notch báo trong vài giây; bấm vào thì mở Spotless.
- [ ] Phím âm lượng: HUD dưới notch, macOS không hiện HUD riêng; loa không chỉnh được (HDMI…) thì để macOS xử lý.
- [ ] Phím độ sáng: chỉnh cả màn tích hợp và màn ngoài; tab Điều khiển kéo được độ sáng, âm lượng,
      đổi độ phân giải/tần số.
- [ ] Thoát app khi màn ngoài đang làm tối phần mềm: màu màn trở lại bình thường.
- [ ] Phát nhạc (Spotify, Apple Music, YouTube trong Brave): hai cánh hiện bìa đĩa + sóng nhạc; dừng ~20 giây thì thu.
- [ ] Rê chuột khi có nhạc: tên bài + ba nút; bấm phát/dừng, bài tiếp/trước đúng app đang phát.
- [ ] Tab Chính khi có nhạc: mục Đang phát, kéo thanh tiến độ để tua; bấm "Đang phát · app" mở app đó.
- [ ] Thoát Đảo Chuyển Động: tiến trình perl của phần Nhạc cũng tự thoát (`pgrep -fl daochuyendong_media`).
- [ ] Cắm sạc: hai cánh hiện "⚡ Đang sạc · 91%" ~2,5 giây rồi thu; rút sạc thì không hiện gì.
- [ ] Kết nối AirPods: hiện tên + % pin (tai yếu hơn) ~3,5 giây; chuột/bàn phím Bluetooth thì không hiện.
- [ ] Pin tụt qua 20% rồi 10% khi chạy pin: mỗi ngưỡng báo đỏ một lần; cắm sạc rồi rút thì tính lại từ đầu.
- [ ] Tải file bằng Brave/Safari: xong thì notch báo tên + dung lượng; kéo biểu tượng vào app khác được;
      "Mở" mở file, nút thư mục hiện trong Finder; file .crdownload/.download đang tải thì không báo.
- [ ] Mở FaceTime/Zoom/Meet: cánh báo "● Camera" / "● Micro · tên app" ~3 giây, sau đó chấm nhỏ ở cánh phải
      tới khi tắt; "Hey Siri" luôn nghe thì không bật chấm.
- [ ] ⌘⇧5 quay màn hình: cánh trái chấm đỏ + thời gian; rê chuột có nút Dừng (⌘⌃⎋). Không đúng thì xem log
      "quay màn hình" để chỉnh điều kiện nhận nút Dừng trên menu bar.
- [ ] ⌘⇧4 chụp: notch hiện ảnh nhỏ (chậm ~5 giây nếu bật "Hiện ảnh thu nhỏ nổi" của macOS); kéo ảnh vào app
      khác được; Chép rồi ⌘V vào chat ra ảnh.
- [ ] Cắm màn 2K (Cài đặt → "Ưu tiên màn ngoài" bật): island chuyển sang giữa mép trên màn 2K, có notch ảo đen
      cao bằng menu bar; rút cáp về lại notch MacBook; tắt tuỳ chọn thì về MacBook ngay. App toàn màn hình ở
      màn kia không làm island ẩn.
- [ ] Cài đặt → Kích cỡ Lớn / Rất lớn: island to đều mà chữ vẫn nét, vùng rê chuột to theo; lúc thu gọn trên notch
      thật vẫn khớp notch, notch ảo màn ngoài rộng theo.
      QUY ƯỚC: mọi con số kích thước trong view của island (cỡ chữ, khung, padding, spacing, bo góc) viết là sc(số)
      (System/IslandScale.swift). KHÔNG dùng scaleEffect để phóng to: macOS kéo giãn ảnh đã vẽ nên chữ bị nhoè.
      sc() đọc IslandScaleStore (@Observable, cần macOS 14) nên view nào gọi sc() trong body tự vẽ lại khi đổi cỡ,
      co giãn mượt theo withAnimation ở Cài đặt. KHÔNG dựng lại island bằng .id() (mất chuyển động, nhảy cỡ giật)
      và KHÔNG lưu sẵn kết quả sc() vào biến dài hạn (struct/model giữ lâu sẽ không đổi theo cỡ).
      Bảng ⌥Tab (SwitcherView) là cửa sổ riêng, không theo Kích cỡ.
- [ ] Cài đặt: tắt Nhạc thì hai cánh nhạc biến mất và perl thoát; tắt HUD thì macOS hiện HUD của nó;
      tắt ⌥Tab thì ⌥Tab trả về cho macOS; bật lại đều chạy ngay, không cần mở lại app.

## Lộ trình

- v1: khung notch (tuần 1), Mac Health, Pomodoro, giữ máy thức, kệ file, cảnh báo từ Spotless.
- v1.5: HUD âm lượng/độ sáng gọn, tab Điều khiển (độ sáng màn ngoài qua DDC, âm lượng, độ phân giải, tần số quét).
- Chuyển cửa sổ có ảnh xem trước (cần quyền Trợ năng và Ghi màn hình), thấy cả cửa sổ ở Space khác / toàn màn hình.
- v1.6 (đang thử): Nhạc qua trợ giúp perl + MediaRemote (cách của mediaremote-adapter, giấy phép BSD-3).
- Không làm: tính năng kiểu Mac Mouse Fix (người dùng đã chốt).

## Liên kết với Spotless Mac

Spotless ghi cảnh báo vào `~/Library/Application Support/DonMac/watch.jsonl` và số liệu vào `metrics.jsonl`.
Đảo Chuyển Động chỉ đọc các file này, không gọi Python định kỳ. Định dạng sẽ có trường `"v"` để hai bên không vỡ khi đổi.
