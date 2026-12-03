#!/usr/bin/env bash
# Builds UlanziMate in release mode and assembles "Ulanzi Mate.app" in .build/.
# Signs with SIGN_IDENTITY if set, else with the local "Ulanzi Mate Dev" identity
# if it exists (scripts/create-dev-cert.sh: permissions survive rebuilds), else ad hoc.
set -euo pipefail

cd "$(dirname "$0")/.."

APP_NAME="Ulanzi Mate"
EXECUTABLE="UlanziMate"
DEV_IDENTITY="Ulanzi Mate Dev"
if [[ -z "${SIGN_IDENTITY:-}" ]]; then
    if security find-certificate -c "$DEV_IDENTITY" >/dev/null 2>&1; then
        SIGN_IDENTITY="$DEV_IDENTITY"
    else
        SIGN_IDENTITY="-"
    fi
fi

swift build -c release --product "$EXECUTABLE"
BIN_DIR="$(swift build -c release --show-bin-path)"

APP=".build/$APP_NAME.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/$EXECUTABLE" "$APP/Contents/MacOS/$EXECUTABLE"
cp Bundle/Info.plist "$APP/Contents/Info.plist"
cp Bundle/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
printf 'APPL????' > "$APP/Contents/PkgInfo"

plutil -lint "$APP/Contents/Info.plist" >/dev/null

codesign --force --options runtime --timestamp=none \
    --entitlements Bundle/UlanziMate.entitlements \
    --sign "$SIGN_IDENTITY" "$APP"

echo "Built $APP (signed: $SIGN_IDENTITY)"
