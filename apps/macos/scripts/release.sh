#!/usr/bin/env bash
# Builds, signs, notarizes, staples, and checksums a distributable Jotlet.zip.
#
# Required:
#   DEVELOPER_ID_APPLICATION  e.g. "Developer ID Application: Name (TEAMID)"
#   NOTARY_PROFILE            a keychain profile created with:
#     xcrun notarytool store-credentials "jotlet-notary" \
#       --apple-id "you@example.com" --team-id "TEAMID" \
#       --password "app-specific-password"
set -euo pipefail

cd "$(dirname "$0")/.."

APP_NAME="Jotlet"
BUILD_DIR="build"
APP="$BUILD_DIR/Build/Products/Release/$APP_NAME.app"
ENTITLEMENTS="Jotlet/Jotlet.entitlements"
DIST="dist"
ZIP="$DIST/$APP_NAME.zip"
CHECKSUMS="$DIST/SHA256SUMS.txt"

if [[ -z "${DEVELOPER_ID_APPLICATION:-}" ]]; then
  echo "Set DEVELOPER_ID_APPLICATION to your Developer ID Application certificate." >&2
  exit 1
fi

if [[ -z "${NOTARY_PROFILE:-}" ]]; then
  echo "Set NOTARY_PROFILE to a keychain profile created with 'xcrun notarytool store-credentials'." >&2
  exit 1
fi

if [[ ! -f "$ENTITLEMENTS" ]]; then
  echo "Missing entitlements file at $ENTITLEMENTS." >&2
  exit 1
fi

echo "Cleaning previous build..."
rm -rf "$BUILD_DIR"

echo "Building Release..."
xcodebuild \
  -project Jotlet.xcodeproj \
  -scheme Jotlet \
  -configuration Release \
  -destination 'generic/platform=macOS' \
  -derivedDataPath "$BUILD_DIR" \
  CODE_SIGN_IDENTITY="$DEVELOPER_ID_APPLICATION" \
  CODE_SIGN_STYLE=Manual \
  OTHER_CODE_SIGN_FLAGS="--timestamp --options runtime" \
  -quiet \
  build

echo "Signing with entitlements..."
codesign \
  --force \
  --options runtime \
  --timestamp \
  --entitlements "$ENTITLEMENTS" \
  --sign "$DEVELOPER_ID_APPLICATION" \
  "$APP"
codesign --verify --deep --strict --verbose=2 "$APP"

mkdir -p "$DIST"
echo "Creating $ZIP..."
rm -f "$ZIP" "$CHECKSUMS"
ditto -c -k --keepParent "$APP" "$ZIP"

echo "Submitting for notarization (this can take a few minutes)..."
xcrun notarytool submit "$ZIP" --keychain-profile "$NOTARY_PROFILE" --wait

echo "Stapling the notarization ticket..."
xcrun stapler staple "$APP"
xcrun stapler validate "$APP"

echo "Verifying Gatekeeper assessment..."
spctl --assess --type execute --verbose=4 "$APP"

# Recreate the zip after stapling so the downloaded app needs no ticket lookup.
rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"

echo "Generating SHA-256 checksum..."
(cd "$DIST" && shasum -a 256 "$(basename "$ZIP")") > "$CHECKSUMS"
cat "$CHECKSUMS"

echo "Done: $ZIP is signed, notarized, stapled, and verified."
