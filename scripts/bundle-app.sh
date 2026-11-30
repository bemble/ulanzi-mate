#!/usr/bin/env bash
# Builds UlanziMate in release mode and assembles "Ulanzi Mate.app" in .build/.
# Signs ad hoc by default; set SIGN_IDENTITY to sign with a real identity.
set -euo pipefail

cd "$(dirname "$0")/.."

APP_NAME="Ulanzi Mate"
EXECUTABLE="UlanziMate"
SIGN_IDENTITY="${SIGN_IDENTITY:--}"

swift build -c release --product "$EXECUTABLE"
BIN_DIR="$(swift build -c release --show-bin-path)"

APP=".build/$APP_NAME.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/$EXECUTABLE" "$APP/Contents/MacOS/$EXECUTABLE"
cp Bundle/Info.plist "$APP/Contents/Info.plist"
printf 'APPL????' > "$APP/Contents/PkgInfo"

plutil -lint "$APP/Contents/Info.plist" >/dev/null

codesign --force --options runtime --timestamp=none \
    --entitlements Bundle/UlanziMate.entitlements \
    --sign "$SIGN_IDENTITY" "$APP"

echo "Built $APP"
