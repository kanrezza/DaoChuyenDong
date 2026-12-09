#!/bin/bash
# Giữ lịch sử Git chỉ mang tên bạn: không có dòng ghi công Claude, Codex hay ChatGPT.
#   bash scripts/no-ai.sh strip <file>   bỏ các dòng ghi công AI khỏi một commit message
#   bash scripts/no-ai.sh check-ident    báo lỗi nếu tác giả/người commit đang mang tên AI
#   bash scripts/no-ai.sh audit          liệt kê commit cũ còn dòng ghi công AI hoặc tác giả AI
set -euo pipefail

PATTERN='claude|anthropic|codex|openai|chatgpt'

usage() {
  echo "Dùng: bash scripts/no-ai.sh [strip <file> | check-ident | audit]" >&2
  exit 1
}

# Bỏ: Co-Authored-By / Signed-off-by / Generated-by / Assisted-by có tên AI,
# dòng "Generated with/by …" nhắc AI, dòng Claude-Session và link phiên claude.ai.
# Phần còn lại của message giữ nguyên; xoá dòng trống thừa ở cuối.
strip_file() {
  local f="$1"
  awk -v pat="$PATTERN" '
    { l = tolower($0) }
    l ~ /^[ \t]*(co-authored-by|signed-off-by|generated-by|assisted-by)[ \t]*:/ && l ~ pat { next }
    l ~ /^[ \t]*claude-session[ \t]*:/ { next }
    l ~ /generated (with|by)/ && l ~ pat { next }
    l ~ /claude\.ai\/code\/session_/ { next }
    { lines[++n] = $0 }
    END {
      while (n > 0 && lines[n] ~ /^[ \t]*$/) n--
      for (i = 1; i <= n; i++) print lines[i]
    }
  ' "$f" > "$f.noai"
  mv "$f.noai" "$f"
}

check_ident() {
  local who
  who="$(git var GIT_AUTHOR_IDENT 2>/dev/null || true) / $(git var GIT_COMMITTER_IDENT 2>/dev/null || true)"
  if printf '%s' "$who" | tr '[:upper:]' '[:lower:]' | grep -Eq "$PATTERN"; then
    echo "Commit bị chặn: tác giả đang mang tên AI ($who)." >&2
    echo "Đặt lại: git config user.name \"Tên bạn\" && git config user.email \"email của bạn\"" >&2
    exit 1
  fi
}

audit() {
  if ! git rev-parse --verify HEAD >/dev/null 2>&1; then
    echo "Chưa có commit nào."
    return 0
  fi
  local tmp found=0 before after who
  tmp="$(mktemp "${TMPDIR:-/tmp}/daochuyendong-audit.XXXXXX")"
  while read -r c; do
    git show -s --format=%B "$c" > "$tmp"
    before=$(grep -cv '^[[:space:]]*$' "$tmp" || true)
    strip_file "$tmp"
    after=$(grep -cv '^[[:space:]]*$' "$tmp" || true)
    who="$(git show -s --format='%an %ae %cn %ce' "$c" | tr '[:upper:]' '[:lower:]')"
    if [ "$before" != "$after" ] || printf '%s' "$who" | grep -Eq "$PATTERN"; then
      git show -s --date=short --format='%h  %ad  %an  %s' "$c"
      found=$((found + 1))
    fi
  done < <(git rev-list --all)
  rm -f "$tmp"
  if [ "$found" -eq 0 ]; then
    echo "Sạch: không commit nào có tác giả AI hay dòng ghi công Claude, Codex, ChatGPT."
  else
    echo "Có $found commit cần xem lại (danh sách ở trên). Lệnh này chỉ liệt kê, không sửa lịch sử."
  fi
}

case "${1:-}" in
  strip)
    [ $# -ge 2 ] || usage
    strip_file "$2"
    ;;
  check-ident)
    check_ident
    ;;
  audit)
    audit
    ;;
  *)
    usage
    ;;
esac
