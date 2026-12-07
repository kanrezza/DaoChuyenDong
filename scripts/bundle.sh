#!/bin/bash
# Build bản Release rồi đóng gói thành build/NotchFlow.app.
# Chỉ cần Command Line Tools (xcode-select --install), không cần Xcode.
set -euo pipefail
cd "$(dirname "$0")/.."

APP=NotchFlow
OUT="build/$APP.app"

swift build -c release --arch arm64
BIN_DIR="$(swift build -c release --arch arm64 --show-bin-path)"

rm -rf "$OUT"
mkdir -p "$OUT/Contents/MacOS" "$OUT/Contents/Resources"
cp "$BIN_DIR/$APP" "$OUT/Contents/MacOS/$APP"
cp Support/Info.plist "$OUT/Contents/Info.plist"

# Ký bằng chứng chỉ Apple Development nếu máy có (quyền Accessibility/Ghi màn hình
# sẽ được giữ qua các lần build). Không có thì ký ad-hoc.
IDENTITY="${SIGN_ID:-}"
if [ -z "$IDENTITY" ]; then
  IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Apple Development/{print $2; exit}' || true)"
fi
if [ -n "$IDENTITY" ]; then
  codesign --force --sign "$IDENTITY" "$OUT"
  echo "Đã ký bằng: $IDENTITY"
else
  codesign --force --sign - "$OUT"
  echo "Chưa có chứng chỉ Apple Development nên ký ad-hoc."
fi

echo "Xong: $OUT ($(du -sh "$OUT" | cut -f1))"
