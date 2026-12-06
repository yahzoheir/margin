#!/usr/bin/env bash
# Builds build/Margin.app from source.
#   ./scripts/build-app.sh            build only
#   ./scripts/build-app.sh --install  build, copy to /Applications and open
#   SIGN_ID="Your Cert" ./scripts/build-app.sh   sign with a real identity instead of ad-hoc
set -euo pipefail
cd "$(dirname "$0")/.."

echo "→ Compiling (release, arm64)…"
swift build -c release --arch arm64
BIN="$(swift build -c release --arch arm64 --show-bin-path)/Margin"

APP="build/Margin.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Margin"
cp Resources/Info.plist "$APP/Contents/Info.plist"

# Use the local "Margin Local Signing" certificate when present, so Accessibility survives rebuilds.
if [[ -z "${SIGN_ID:-}" ]] && security find-identity -p codesigning 2>/dev/null | grep -q '"Margin Local Signing"'; then
  SIGN_ID="Margin Local Signing"
fi
echo "→ Signing (${SIGN_ID:-ad-hoc})…"
codesign --force --sign "${SIGN_ID:--}" "$APP"

echo "✓ Built $APP"

if [[ "${1:-}" == "--install" ]]; then
  pkill -x Margin 2>/dev/null || true
  rm -rf /Applications/Margin.app
  cp -R "$APP" /Applications/Margin.app
  open /Applications/Margin.app
  echo "✓ Installed to /Applications and launched"
fi
