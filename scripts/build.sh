#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
XCODE_DIR="${DEVELOPER_DIR:-/Applications/Xcode-14.3.0.app/Contents/Developer}"
SDK_PATH="$(DEVELOPER_DIR="$XCODE_DIR" /usr/bin/xcrun --sdk macosx --show-sdk-path)"
SWIFTC="$XCODE_DIR/Toolchains/XcodeDefault.xctoolchain/usr/bin/swiftc"

cd "$ROOT_DIR"
mkdir -p .build/debug .build/module-cache
mkdir -p Resources

ICON_SOURCE="../perfectpixel-rebuilt/public/assets/images/icons/128.png"
cp "$ICON_SOURCE" Resources/AppIcon.png
sips -s format icns "$ICON_SOURCE" --out Resources/AppIcon.icns >/dev/null

"$SWIFTC" \
  -target arm64-apple-macosx12.0 \
  -sdk "$SDK_PATH" \
  -F "$XCODE_DIR/Platforms/MacOSX.platform/Developer/Library/Frameworks" \
  -module-cache-path .build/module-cache \
  Sources/PerfectPixelFloating/main.swift \
  -o .build/debug/perfectpixel-floating

APP_DIR=".build/PerfectPixel Floating.app"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"
cp .build/debug/perfectpixel-floating "$MACOS_DIR/PerfectPixel Floating"

cp Resources/AppIcon.icns "$RESOURCES_DIR/AppIcon.icns"
cp Resources/AppIcon.png "$RESOURCES_DIR/AppIcon.png"

cat > "$CONTENTS_DIR/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key>
  <string>PerfectPixel Floating</string>
  <key>CFBundleIdentifier</key>
  <string>local.perfectpixel.floating</string>
  <key>CFBundleName</key>
  <string>PerfectPixel Floating</string>
  <key>CFBundleIconFile</key>
  <string>AppIcon</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>0.1.0</string>
  <key>CFBundleVersion</key>
  <string>1</string>
  <key>LSMinimumSystemVersion</key>
  <string>12.0</string>
  <key>LSUIElement</key>
  <true/>
</dict>
</plist>
PLIST

echo "$ROOT_DIR/$APP_DIR"
