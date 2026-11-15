#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
BUILD_DIR="$ROOT_DIR/build"
STAGING_BUNDLE="$BUILD_DIR/Clonck.app"
APP_BUNDLE="/Applications/Clonck.app"
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"

echo "==> Generating AppIcon.icns..."
if [[ ! -f "$ROOT_DIR/Resources/AppIcon.icns" ]]; then
    swift "$ROOT_DIR/Tools/GenerateIcon.swift" "$ROOT_DIR/Resources"
fi

echo "==> Checking switch sound packs..."
if [[ ! -d "$ROOT_DIR/Resources/Sounds/cherrymx_black_pbt" ]]; then
    echo "Error: Sounds missing at $ROOT_DIR/Resources/Sounds" >&2
    exit 1
fi

echo "==> Building Clonck (release)..."
cd "$ROOT_DIR"
swift build -c release

BIN_PATH="$(swift build -c release --show-bin-path)/Clonck"
if [[ ! -f "$BIN_PATH" ]]; then
    echo "Error: compiled binary not found at $BIN_PATH" >&2
    exit 1
fi

echo "==> Installing $APP_BUNDLE..."
killall Clonck 2>/dev/null || true
if [[ -e "$STAGING_BUNDLE" ]]; then
    "$LSREGISTER" -u "$STAGING_BUNDLE" 2>/dev/null || true
    rm -rf "$STAGING_BUNDLE"
fi
if [[ -e "$APP_BUNDLE" ]]; then
    "$LSREGISTER" -u "$APP_BUNDLE" 2>/dev/null || true
    rm -rf "$APP_BUNDLE"
fi

mkdir -p "$APP_BUNDLE/Contents/MacOS"
mkdir -p "$APP_BUNDLE/Contents/Resources"

cp "$BIN_PATH" "$APP_BUNDLE/Contents/MacOS/Clonck"
cp "$ROOT_DIR/Resources/Info.plist" "$APP_BUNDLE/Contents/Info.plist"
cp "$ROOT_DIR/Resources/AppIcon.icns" "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
cp -R "$ROOT_DIR/Resources/Sounds" "$APP_BUNDLE/Contents/Resources/Sounds"
printf "APPL????" > "$APP_BUNDLE/Contents/PkgInfo"

echo "==> Ad-hoc code signing $APP_BUNDLE..."
codesign --force --deep --sign - --identifier com.ismail.clonck "$APP_BUNDLE"

echo "==> Registering and verifying bundle..."
"$LSREGISTER" -f "$APP_BUNDLE"
codesign --verify --deep --strict "$APP_BUNDLE"
echo "Installed successfully: $APP_BUNDLE"
du -sh "$APP_BUNDLE"
