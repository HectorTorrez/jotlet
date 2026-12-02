#!/usr/bin/env bash
# Builds Jotlet in Release mode and installs it into /Applications.
set -euo pipefail

cd "$(dirname "$0")/.."

BUILD_DIR="build"
APP="$BUILD_DIR/Build/Products/Release/Jotlet.app"
DEST="${INSTALL_DIR:-/Applications}/Jotlet.app"

xcodebuild \
  -project Jotlet.xcodeproj \
  -scheme Jotlet \
  -configuration Release \
  -destination 'generic/platform=macOS' \
  -derivedDataPath "$BUILD_DIR" \
  -quiet \
  build

osascript -e 'quit app "Jotlet"' 2>/dev/null || true
rm -rf "$DEST"
cp -R "$APP" "$DEST"
echo "Installed Jotlet to $DEST"

# Jotlet was previously called Blink. Quit and remove the old copy; Jotlet moves
# its notes and settings over on first launch.
LEGACY="$(dirname "$DEST")/Blink.app"
if [[ -d "$LEGACY" ]] && [[ "$(defaults read "$LEGACY/Contents/Info" CFBundleIdentifier 2>/dev/null)" == "com.hectortorrez.blink" ]]; then
  osascript -e 'quit app id "com.hectortorrez.blink"' 2>/dev/null || true
  rm -rf "$LEGACY"
  echo "Removed the old Blink.app (your notes carry over to Jotlet)"
fi

if [[ "${1:-}" == "--zip" ]]; then
  mkdir -p dist
  ditto -c -k --keepParent "$APP" dist/Jotlet.zip
  echo "Packaged dist/Jotlet.zip"
fi
