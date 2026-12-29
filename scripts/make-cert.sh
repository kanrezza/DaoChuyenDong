#!/bin/bash
# Tạo một lần chứng chỉ ký code tự ký tên "DaoChuyenDong Dev" trong keychain đăng nhập.
# Vì sao cần: macOS nhớ quyền Trợ năng / Ghi màn hình theo chữ ký của app.
# Ký ad-hoc thì mỗi lần build là một chữ ký mới, phải cấp quyền lại; ký bằng chứng chỉ này thì quyền được giữ.
# Không cần Xcode, không cần tài khoản Apple Developer.
set -euo pipefail
# Khoá riêng tạm thời chỉ chủ máy đọc được, và bị xoá ngay sau khi nhập vào keychain.
umask 077

NAME="DaoChuyenDong Dev"
KEYCHAIN="$HOME/Library/Keychains/login.keychain-db"

if security find-identity -p codesigning 2>/dev/null | grep -q "\"$NAME\""; then
  echo "Đã có chứng chỉ \"$NAME\", không cần tạo lại."
  exit 0
fi

WORK="$(mktemp -d "${TMPDIR:-/tmp}/daochuyendong-cert.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

cat > "$WORK/cert.cnf" <<EOF
[ req ]
distinguished_name = dn
x509_extensions = ext
prompt = no
[ dn ]
CN = $NAME
[ ext ]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
EOF

# Dùng openssl có sẵn của macOS (LibreSSL) để file .p12 tương thích với lệnh security.
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 \
  -config "$WORK/cert.cnf" -keyout "$WORK/key.pem" -out "$WORK/cert.pem" 2>/dev/null
/usr/bin/openssl pkcs12 -export -inkey "$WORK/key.pem" -in "$WORK/cert.pem" \
  -name "$NAME" -out "$WORK/cert.p12" -passout pass:daochuyendong
security import "$WORK/cert.p12" -k "$KEYCHAIN" -P daochuyendong -T /usr/bin/codesign

echo "Đã tạo chứng chỉ \"$NAME\"."
echo "Lần build đầu tiên macOS có thể hỏi cho codesign dùng khoá: chọn \"Luôn cho phép\"."
