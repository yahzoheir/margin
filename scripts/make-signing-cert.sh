#!/usr/bin/env bash
# Creates a self-signed "Margin Local Signing" code-signing certificate in your login keychain.
# Run it once. build-app.sh then signs with it automatically, so macOS keeps Margin's
# Accessibility permission across rebuilds (ad-hoc builds lose it every time).
#
# Remove it any time in Keychain Access (search "Margin Local Signing").
set -euo pipefail

NAME="Margin Local Signing"
if security find-identity -p codesigning 2>/dev/null | grep -q "\"${NAME}\""; then
  echo "✓ \"${NAME}\" already exists"
  exit 0
fi

TMP="$(mktemp -d)"
trap 'rm -rf "${TMP}"' EXIT
cat > "${TMP}/cert.cnf" <<EOF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = ${NAME}
[ext]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
EOF

/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 \
  -keyout "${TMP}/key.pem" -out "${TMP}/cert.pem" -config "${TMP}/cert.cnf" 2>/dev/null
PASS="$(/usr/bin/openssl rand -hex 12)"
/usr/bin/openssl pkcs12 -export -inkey "${TMP}/key.pem" -in "${TMP}/cert.pem" \
  -out "${TMP}/cert.p12" -name "${NAME}" -passout "pass:${PASS}"
security import "${TMP}/cert.p12" -k "${HOME}/Library/Keychains/login.keychain-db" -P "${PASS}" -T /usr/bin/codesign

echo "✓ Created \"${NAME}\". Now run ./scripts/build-app.sh --install"
