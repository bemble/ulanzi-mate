#!/usr/bin/env bash
# Builds UlanziMate in release mode and assembles "Ulanzi Mate.app" in .build/.
# Signs with SIGN_IDENTITY if set, else with the local "Ulanzi Mate Dev" identity
# if it exists (scripts/create-dev-cert.sh: permissions survive rebuilds), else ad hoc.
# UNIVERSAL=1 builds for Apple Silicon and Intel; VERSION=1.x sets the app version.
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

BUILD_ARGS=(-c release)
if [[ "${UNIVERSAL:-0}" == 1 ]]; then
    BUILD_ARGS+=(--arch arm64 --arch x86_64)
fi
swift build "${BUILD_ARGS[@]}" --product "$EXECUTABLE"
BIN_DIR="$(swift build "${BUILD_ARGS[@]}" --show-bin-path)"

APP=".build/$APP_NAME.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/$EXECUTABLE" "$APP/Contents/MacOS/$EXECUTABLE"
cp Bundle/Info.plist "$APP/Contents/Info.plist"
cp Bundle/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
printf 'APPL????' > "$APP/Contents/PkgInfo"

if [[ -n "${VERSION:-}" ]]; then
    /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP/Contents/Info.plist"
    /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $VERSION" "$APP/Contents/Info.plist"
fi
plutil -lint "$APP/Contents/Info.plist" >/dev/null

codesign --force --options runtime --timestamp=none \
    --entitlements Bundle/UlanziMate.entitlements \
    ${SIGN_KEYCHAIN:+--keychain "$SIGN_KEYCHAIN"} \
    --sign "$SIGN_IDENTITY" "$APP"

echo "Built $APP (signed: $SIGN_IDENTITY)"
