#!/bin/bash
# Kiểm tra toàn diện trước khi gửi app cho người khác:  bash scripts/check.sh
#   1. Biên dịch lại từ đầu, đếm lỗi và cảnh báo
#   2. Build Release, ký, cài vào /Applications và mở (như scripts/dev.sh run)
#   3. Chữ ký: hợp lệ, hardened runtime, thư viện nhạc, không entitlement lạ
#   4. Không có code mạng trong mã nguồn, app không mở kết nối mạng nào
#   5. Tự kiểm tra trong app: quyền, hàm hệ thống, màn hình, cửa sổ, nhạc, phím tắt…
#   6. CPU và RAM lúc rảnh
#   7. Báo cáo sập (crash) gần đây
# Không cần mạng, không gửi gì ra ngoài. Kết quả lưu ở build/check-result.txt.
# Phần cần thao tác tay (⌥Tab, toàn màn hình, nhiều màn…): xem TESTING.md.
set -uo pipefail
cd "$(dirname "$0")/.."

APP=DaoChuyenDong
INSTALLED="/Applications/$APP.app"
REPORT="$HOME/Library/Logs/$APP/self-test.txt"
FAILS=0
WARNS=0
mkdir -p build
exec > >(tee build/check-result.txt) 2>&1

step() { printf '\n== %s ==\n' "$1"; }
ok()   { printf '✅ %s\n' "$1"; }
warn() { printf '⚠️  %s\n' "$1"; WARNS=$((WARNS + 1)); }
fail() { printf '❌ %s\n' "$1"; FAILS=$((FAILS + 1)); }

echo "Kiểm tra $APP — $(date '+%Y-%m-%d %H:%M'), macOS $(sw_vers -productVersion), $(git rev-parse --short HEAD 2>/dev/null)"

step "1. Biên dịch lại từ đầu (Debug)"
rm -rf .build/check
if swift build -c debug --arch arm64 --build-path .build/check > build/check-build.log 2>&1; then
  ok "Biên dịch được"
else
  fail "Biên dịch lỗi:"
  grep -E "error:" build/check-build.log | sed 's|.*/Sources/|Sources/|' | head -20
  step "Tổng kết"
  echo "$FAILS lỗi, $WARNS cảnh báo. Sửa lỗi biên dịch trước rồi chạy lại."
  exit 1
fi
WARNINGS=$(grep "warning:" build/check-build.log | sort -u | wc -l | tr -d ' ')
if [ "$WARNINGS" -gt 0 ]; then
  warn "$WARNINGS cảnh báo biên dịch:"
  grep "warning:" build/check-build.log | sed 's|.*/Sources/|Sources/|' | sort -u | head -20
else
  ok "Không có cảnh báo biên dịch"
fi

step "2. Build Release, ký, cài và mở"
if bash scripts/dev.sh run > build/check-install.log 2>&1; then
  ok "Đã cài vào $INSTALLED và mở"
else
  fail "Không build hoặc cài được bản Release (xem build/check-install.log):"
  tail -15 build/check-install.log
fi

step "3. Chữ ký"
if codesign --verify --deep --strict "$INSTALLED" 2>/dev/null; then
  ok "Chữ ký hợp lệ, kể cả thư viện bên trong"
else
  fail "Chữ ký không hợp lệ"
fi
INFO=$(codesign -dv "$INSTALLED" 2>&1)
if echo "$INFO" | grep -q "flags=.*runtime"; then
  ok "Bật hardened runtime"
else
  fail "Chưa bật hardened runtime"
fi
AUTHORITY=$(codesign -dvv "$INSTALLED" 2>&1 | awk -F= '/^Authority/{print $2; exit}')
if [ -n "$AUTHORITY" ]; then
  ok "Ký bằng chứng chỉ: $AUTHORITY"
else
  warn "Ký ad-hoc: macOS sẽ hỏi lại quyền sau mỗi lần build (chạy một lần: bash scripts/make-cert.sh)"
fi
LIB="$INSTALLED/Contents/Frameworks/libDaoChuyenDongMedia.dylib"
if codesign --verify --strict "$LIB" 2>/dev/null; then
  ok "Thư viện nhạc được ký"
else
  fail "Thư viện nhạc chưa ký hoặc bị sửa"
fi
ENTITLEMENTS=$(codesign -d --entitlements - "$INSTALLED" 2>/dev/null | grep -c "<key>" || true)
if [ "${ENTITLEMENTS:-0}" -eq 0 ]; then
  ok "Không xin entitlement đặc biệt nào"
else
  warn "App có $ENTITLEMENTS entitlement (xem: codesign -d --entitlements - $INSTALLED)"
fi

step "4. Mạng"
NETWORK_CODE=$(grep -rnE "URLSession|URLRequest|NWConnection|NWListener|CFSocket|CFStream|socket\(" Sources || true)
if [ -z "$NETWORK_CODE" ]; then
  ok "Mã nguồn không có code mạng"
else
  fail "Mã nguồn có code mạng:"
  echo "$NETWORK_CODE" | head -10
fi
sleep 3
PID=$(pgrep -x "$APP" | head -1)
if [ -z "$PID" ]; then
  fail "App không chạy sau khi cài (mở bằng tay rồi chạy lại)"
else
  CONNECTIONS=""
  for p in $PID $(pgrep -P "$PID"); do
    CONNECTIONS+=$(lsof -nP -a -p "$p" -i 2>/dev/null | tail -n +2)
  done
  if [ -z "$CONNECTIONS" ]; then
    ok "App và trợ giúp nhạc không mở kết nối mạng nào"
  else
    fail "Có kết nối mạng:"
    echo "$CONNECTIONS"
  fi
fi

step "5. Tự kiểm tra trong app"
rm -f "$REPORT"
open -W -n "$INSTALLED" --args --self-test
if [ -f "$REPORT" ]; then
  sed '1,2d' "$REPORT"
  FAILS=$((FAILS + $(grep -c '^❌' "$REPORT" || true)))
  WARNS=$((WARNS + $(grep -c '^⚠️' "$REPORT" || true)))
else
  fail "Không thấy báo cáo tự kiểm tra ở $REPORT"
fi

step "6. CPU và RAM lúc rảnh"
if [ -n "${PID:-}" ] && kill -0 "$PID" 2>/dev/null; then
  sleep 5
  RSS=$(ps -o rss= -p "$PID" | tr -d ' ')
  MB=$(( ${RSS:-0} / 1024 ))
  CPU=$(top -l 2 -s 2 -pid "$PID" -stats cpu | tail -1 | tr -d ' ')
  if [ "$MB" -gt 200 ]; then warn "RAM ${MB} MB (cao)"; else ok "RAM ${MB} MB"; fi
  if [ "${CPU%.*}" -ge 3 ] 2>/dev/null; then warn "CPU ${CPU}% lúc rảnh (cao)"; else ok "CPU ${CPU}% lúc rảnh"; fi
else
  warn "Bỏ qua: app không chạy"
fi

step "7. Báo cáo sập (7 ngày qua)"
CRASHES=$(find "$HOME/Library/Logs/DiagnosticReports" -maxdepth 1 -name "$APP*" -mtime -7 2>/dev/null)
if [ -z "$CRASHES" ]; then
  ok "Không có báo cáo sập"
else
  fail "Có báo cáo sập (gửi file này để sửa):"
  echo "$CRASHES" | xargs -n1 basename
fi

step "Tổng kết"
echo "$FAILS lỗi, $WARNS cảnh báo. Kết quả lưu ở build/check-result.txt."
echo "Phần cần thao tác tay (⌥Tab, toàn màn hình, nhiều màn…): làm theo TESTING.md."
[ "$FAILS" -eq 0 ]
