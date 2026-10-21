#!/bin/bash
set -e
APP="LoulouBar"
VERSION=$(cat VERSION 2>/dev/null || echo "0.0")
BUNDLE="$APP.app"
rm -rf "$BUNDLE"
mkdir -p "$BUNDLE/Contents/MacOS"

echo "compiling..."
swiftc -O -o "$BUNDLE/Contents/MacOS/$APP" src/*.swift -framework Cocoa -framework IOKit -target arm64-apple-macosx14.0

cat > "$BUNDLE/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key><string>$APP</string>
  <key>CFBundleIdentifier</key><string>ca.loulou.touchbar</string>
  <key>CFBundleName</key><string>$APP</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSDocumentsFolderUsageDescription</key><string>LoulouBar reads your deadlines list and records power cuts in your Documents/loulou folder.</string>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

echo "ad-hoc signing..."
codesign --force --deep --sign - "$BUNDLE"
codesign -dv "$BUNDLE" 2>&1 | head -3
echo "built: $(pwd)/$BUNDLE  (version $VERSION)"
