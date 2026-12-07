#!/bin/bash
# Build bản Release rồi đóng gói thành build/NotchFlow.app.
# Chỉ cần Command Line Tools (xcode-select --install), không cần Xcode.
set -euo pipefail
cd "$(dirname "$0")/.."

APP=NotchFlow
OUT="build/$APP.app"

swift build -c release --arch arm64 --product "$APP"
# Trợ giúp "Đang phát" (thư viện để /usr/bin/perl nạp, xem Sources/NotchFlowMedia).
swift build -c release --arch arm64 --product NotchFlowMedia
BIN_DIR="$(swift build -c release --arch arm64 --show-bin-path)"
MEDIA_LIB="libNotchFlowMedia.dylib"

rm -rf "$OUT"
mkdir -p "$OUT/Contents/MacOS" "$OUT/Contents/Resources" "$OUT/Contents/Frameworks"
cp "$BIN_DIR/$APP" "$OUT/Contents/MacOS/$APP"
cp "$BIN_DIR/$MEDIA_LIB" "$OUT/Contents/Frameworks/$MEDIA_LIB"
cp Support/Info.plist "$OUT/Contents/Info.plist"

# Chọn chữ ký: SIGN_ID (nếu đặt) → chứng chỉ "NotchFlow Dev" (tạo bằng scripts/make-cert.sh)
# → Apple Development → ad-hoc. Chữ ký ổn định giúp macOS giữ quyền Trợ năng / Ghi màn hình qua các lần build.
IDENTITY="${SIGN_ID:-}"
if [ -z "$IDENTITY" ] && security find-identity -p codesigning 2>/dev/null | grep -q '"NotchFlow Dev"'; then
  IDENTITY="NotchFlow Dev"
fi
if [ -z "$IDENTITY" ]; then
  IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Apple Development/{print $2; exit}' || true)"
fi
if [ -n "$IDENTITY" ]; then
  # Ký thư viện bên trong trước, rồi mới ký cả app.
  codesign --force --timestamp=none --sign "$IDENTITY" "$OUT/Contents/Frameworks/$MEDIA_LIB"
  codesign --force --timestamp=none --sign "$IDENTITY" "$OUT"
  echo "Đã ký bằng: $IDENTITY"
else
  codesign --force --sign - "$OUT/Contents/Frameworks/$MEDIA_LIB"
  codesign --force --sign - "$OUT"
  echo "Ký ad-hoc. Chạy một lần: bash scripts/make-cert.sh để macOS không bắt cấp lại quyền sau mỗi lần build."
fi

echo "Xong: $OUT ($(du -sh "$OUT" | cut -f1))"
