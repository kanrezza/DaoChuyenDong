#!/bin/bash
# Lệnh làm việc hằng ngày với Đảo Chuyển Động (DaoChuyenDong).
#   bash scripts/dev.sh build             build Debug để kiểm tra lỗi biên dịch
#   bash scripts/dev.sh run               build Release, cài vào /Applications (ổ trong) rồi mở từ đó,
#                                         nên rút ổ BIWIN ra app vẫn chạy (install là tên khác của run)
#   bash scripts/dev.sh try               build rồi mở thẳng build/DaoChuyenDong.app trên BIWIN, không cài
#   bash scripts/dev.sh stop              tắt app
#   bash scripts/dev.sh clean             xoá thư mục build trong dự án (.build, build)
#   bash scripts/dev.sh commit "nội dung" commit mọi thay đổi, chỉ mang tên bạn (không ghi công AI)
#   bash scripts/dev.sh hooks             cài hook tự bỏ dòng ghi công AI cho mọi commit
#   bash scripts/dev.sh audit             liệt kê commit cũ có tác giả hay dòng ghi công AI
set -euo pipefail
cd "$(dirname "$0")/.."

APP=DaoChuyenDong
BUNDLE="build/$APP.app"
# Tên cũ trước khi đổi tên: tắt và gỡ bản cũ khi cài bản mới, để không chạy hai island cùng lúc.
OLD_APP=NotchFlow

remove_old_app() {
  pkill -x "$OLD_APP" || true
  if [ -d "/Applications/$OLD_APP.app" ]; then
    rm -rf "/Applications/$OLD_APP.app" "build/$OLD_APP.app"
    echo "Đã gỡ bản cũ /Applications/$OLD_APP.app (Cài đặt và kệ file được app mới tự chép sang)."
  fi
}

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
    remove_old_app
    pkill -x "$APP" || true
    rm -rf "/Applications/$APP.app"
    ditto "$BUNDLE" "/Applications/$APP.app"
    open "/Applications/$APP.app"
    echo "Đã cài vào /Applications/$APP.app và mở từ ổ trong."
    ;;
  try)
    bash scripts/bundle.sh
    pkill -x "$OLD_APP" || true
    pkill -x "$APP" || true
    open "$BUNDLE"
    ;;
  stop)
    pkill -x "$APP" || true
    pkill -x "$OLD_APP" || true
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
    echo "Dùng: bash scripts/dev.sh [build|run|stop|install|clean|commit \"nội dung\"|hooks|audit]"
    exit 1
    ;;
esac
