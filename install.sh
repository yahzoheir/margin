#!/usr/bin/env bash
# Installs (or updates) Margin from the latest GitHub release.
#   curl -fsSL https://raw.githubusercontent.com/yahzoheir/margin/main/install.sh | bash
#
# Files fetched with curl aren't quarantined, so macOS opens Margin without the
# "can't verify" warning. Nothing is installed besides Margin.app.
set -euo pipefail

URL="https://github.com/yahzoheir/margin/releases/latest/download/Margin.zip"

if [[ "$(uname -m)" != "arm64" ]]; then
  echo "✗ Margin needs an Apple silicon Mac (M1 or later)." >&2
  exit 1
fi
major="$(sw_vers -productVersion | cut -d. -f1)"
if (( major < 14 )); then
  echo "✗ Margin needs macOS 14 Sonoma or later (you have $(sw_vers -productVersion))." >&2
  exit 1
fi

# /Applications if we can write to it, otherwise ~/Applications (no admin password needed).
DEST="/Applications"
if [[ ! -w "${DEST}" ]]; then
  DEST="${HOME}/Applications"
  mkdir -p "${DEST}"
fi

TMP="$(mktemp -d)"
trap 'rm -rf "${TMP}"' EXIT

echo "→ Downloading Margin…"
curl -fsSL "${URL}" -o "${TMP}/Margin.zip"
ditto -x -k "${TMP}/Margin.zip" "${TMP}"
[[ -d "${TMP}/Margin.app" ]] || { echo "✗ Download didn't contain Margin.app" >&2; exit 1; }

echo "→ Installing to ${DEST}…"
pkill -x Margin 2>/dev/null && sleep 1 || true
rm -rf "${DEST}/Margin.app"
ditto "${TMP}/Margin.app" "${DEST}/Margin.app"
xattr -dr com.apple.quarantine "${DEST}/Margin.app" 2>/dev/null || true

open "${DEST}/Margin.app"
echo "✓ Margin is running. Look for the dashed rectangle in your menu bar."
echo
echo "Last step: turn on Margin in System Settings → Privacy & Security → Accessibility."
echo "Then slide a finger along the right edge of your trackpad to change the volume."
open "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility" 2>/dev/null || true
