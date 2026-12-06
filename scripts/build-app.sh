#!/usr/bin/env bash
# Builds build/Margin.app and build/Margin.zip (the release download) from source.
#   ./scripts/build-app.sh            build only
#   ./scripts/build-app.sh --install  build, copy to /Applications and open
#   SIGN_ID="Your Cert" ./scripts/build-app.sh   sign with a specific identity
set -euo pipefail
cd "$(dirname "$0")/.."

echo "→ Compiling (release, arm64)…"
swift build -c release --arch arm64
BIN="$(swift build -c release --arch arm64 --show-bin-path)/Margin"

# Assemble and sign outside the project folder: if it lives in an iCloud-synced folder
# (like Desktop or Documents), iCloud keeps adding metadata that breaks code signing.
STAGE="$(mktemp -d)"
trap 'rm -rf "${STAGE}"' EXIT
APP="${STAGE}/Margin.app"
mkdir -p "${APP}/Contents/MacOS" "${APP}/Contents/Resources"
cp "${BIN}" "${APP}/Contents/MacOS/Margin"
cp Resources/Info.plist "${APP}/Contents/Info.plist"
xattr -cr "${APP}"

# Use the local "Margin Local Signing" certificate when present, so Accessibility survives rebuilds.
if [[ -z "${SIGN_ID:-}" ]] && security find-identity -p codesigning 2>/dev/null | grep -q '"Margin Local Signing"'; then
  SIGN_ID="Margin Local Signing"
fi
echo "→ Signing (${SIGN_ID:-ad-hoc})…"
codesign --force --sign "${SIGN_ID:--}" "${APP}"
codesign --verify --strict "${APP}"

mkdir -p build
rm -rf build/Margin.app build/Margin.zip
ditto -c -k --keepParent "${APP}" build/Margin.zip
ditto "${APP}" build/Margin.app
echo "✓ Built build/Margin.app and build/Margin.zip"

if [[ "${1:-}" == "--install" ]]; then
  pkill -x Margin 2>/dev/null && sleep 1 || true
  rm -rf /Applications/Margin.app
  ditto "${APP}" /Applications/Margin.app
  codesign --verify --strict /Applications/Margin.app
  open /Applications/Margin.app
  echo "✓ Installed to /Applications and launched"
fi
