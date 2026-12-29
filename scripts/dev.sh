#!/bin/bash
# Lệnh làm việc hằng ngày với Đảo Chuyển Động (DaoChuyenDong).
#   bash scripts/dev.sh build             build Debug để kiểm tra lỗi biên dịch
#   bash scripts/dev.sh run               build Release, cài vào /Applications (ổ trong) rồi mở từ đó,
#                                         nên rút ổ BIWIN ra app vẫn chạy (install là tên khác của run)
#   bash scripts/dev.sh try               build rồi mở thẳng build/DaoChuyenDong.app trên BIWIN, không cài
#   bash scripts/dev.sh release           đóng gói build/DaoChuyenDong-<phiên bản>.zip để gửi người khác
#   bash scripts/dev.sh check             kiểm tra toàn diện (biên dịch, chữ ký, mạng, tự kiểm tra…), xem TESTING.md
#                                         (AirDrop, Zalo) hoặc đưa lên GitHub Releases
#   bash scripts/dev.sh stop              tắt app
#   bash scripts/dev.sh clean             xoá thư mục build trong dự án (.build, build)
#   bash scripts/dev.sh commit "nội dung" commit mọi thay đổi, chỉ mang tên bạn (không ghi công AI)
#   bash scripts/dev.sh hooks             cài hook tự bỏ dòng ghi công AI cho mọi commit
#   bash scripts/dev.sh audit             liệt kê commit cũ có tác giả hay dòng ghi công AI
set -euo pipefail
cd "$(dirname "$0")/.."

APP=DaoChuyenDong
BUNDLE="build/$APP.app"

# Hook commit-msg: chạy cho MỌI commit, kể cả commit do Claude Code hay Codex tạo.
install_hooks() {
  [ -d .git ] || git init -q
  local dir
  dir="$(git rev-parse --git-dir)/hooks"
  mkdir -p "$dir"
  cat > "$dir/commit-msg" <<'HOOK'
#!/bin/bash
# Do scripts/dev.sh cài: bỏ dòng ghi công AI và chặn commit có tác giả mang tên AI.
root="$(git rev-parse --show-toplevel)"
bash "$root/scripts/no-ai.sh" check-ident || exit 1
bash "$root/scripts/no-ai.sh" strip "$1"
HOOK
  chmod +x "$dir/commit-msg"
  if [ -n "$(git config --get core.hooksPath || true)" ]; then
    echo "Lưu ý: core.hooksPath đang được đặt nên hook trong .git/hooks có thể không chạy." >&2
  fi
}

case "${1:-run}" in
  build)
    swift build
    ;;
  app)
    bash scripts/bundle.sh
    ;;
  run|install)
    # App chạy từ ổ trong: rút BIWIN ra vẫn dùng được, và mở cùng macOS được.
    bash scripts/bundle.sh
    pkill -x "$APP" || true
    rm -rf "/Applications/$APP.app"
    ditto "$BUNDLE" "/Applications/$APP.app"
    # Báo Finder vẽ lại biểu tượng (không thì có thể vẫn hiện biểu tượng cũ đã lưu đệm).
    touch "/Applications/$APP.app"
    open "/Applications/$APP.app"
    echo "Đã cài vào /Applications/$APP.app và mở từ ổ trong."
    ;;
  try)
    bash scripts/bundle.sh
    pkill -x "$APP" || true
    open "$BUNDLE"
    ;;
  release)
    # Bản để người khác cài: ký bằng cùng chứng chỉ, nên cập nhật bản mới thì máy họ vẫn giữ quyền đã cấp.
    bash scripts/bundle.sh
    VERSION="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' Support/Info.plist)"
    ZIP="build/$APP-$VERSION.zip"
    rm -f "$ZIP"
    ditto -c -k --keepParent "$BUNDLE" "$ZIP"
    # Mã SHA-256 để người nhận so, chắc file không bị đổi trên đường gửi (xem SECURITY.md).
    (cd build && shasum -a 256 "$(basename "$ZIP")" > "$(basename "$ZIP").sha256")
    echo "Xong: $ZIP ($(du -h "$ZIP" | cut -f1)). Người nhận làm theo README → Cài bản dựng sẵn."
    echo "SHA-256: $(cut -d' ' -f1 "$ZIP.sha256")"
    ;;
  check)
    exec bash scripts/check.sh
    ;;
  stop)
    pkill -x "$APP" || true
    ;;
  clean)
    rm -rf .build build
    ;;
  hooks)
    install_hooks
    echo "Đã cài hook: mọi commit sẽ tự bỏ dòng ghi công Claude, Codex, ChatGPT."
    ;;
  commit)
    shift
    if [ $# -lt 1 ] || [ -z "$*" ]; then
      echo 'Dùng: bash scripts/dev.sh commit "nội dung commit"'
      exit 1
    fi
    install_hooks
    if ! git config user.name >/dev/null || ! git config user.email >/dev/null; then
      echo 'Chưa đặt tên/email Git. Chạy một lần:'
      echo '  git config --global user.name "Tên bạn"'
      echo '  git config --global user.email "email của bạn"'
      exit 1
    fi
    bash scripts/no-ai.sh check-ident
    msg="$(mktemp "${TMPDIR:-/tmp}/daochuyendong-msg.XXXXXX")"
    printf '%s\n' "$*" > "$msg"
    bash scripts/no-ai.sh strip "$msg"
    git add -A
    git commit -q -F "$msg"
    rm -f "$msg"
    git log -1 --format='Đã commit %h · tác giả %an <%ae>'
    ;;
  audit)
    bash scripts/no-ai.sh audit
    ;;
  *)
    echo "Dùng: bash scripts/dev.sh [build|run|try|release|check|stop|clean|commit \"nội dung\"|hooks|audit]"
    exit 1
    ;;
esac
