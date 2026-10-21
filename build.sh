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
  <key>NSAppleEventsUsageDescription</key><string>LoulouBar looks at the page open in Safari so the doctor can study along on study sites and the mug can keep an eye on distractions during a focus session. Nothing leaves this Mac.</string>
  <key>NSCalendarsUsageDescription</key><string>LoulouBar shows what is next on your calendar in the greeting and gives you a heads-up before a class.</string>
  <key>NSCalendarsFullAccessUsageDescription</key><string>LoulouBar shows what is next on your calendar in the greeting and gives you a heads-up before a class.</string>
  <key>NSContactsUsageDescription</key><string>LoulouBar reads your contacts' birthdays to tell you whose birthday it is today.</string>
  <key>NSLocationUsageDescription</key><string>LoulouBar notices when you are at the hospital, so the doctor wears her scrubs and the clinical tools come first.</string>
  <key>NSLocationWhenInUseUsageDescription</key><string>LoulouBar notices when you are at the hospital, so the doctor wears her scrubs and the clinical tools come first.</string>
  <key>NSLocationAlwaysAndWhenInUseUsageDescription</key><string>LoulouBar notices when you are at the hospital, so the doctor wears her scrubs and the clinical tools come first.</string>
  <key>NSMicrophoneUsageDescription</key><string>LoulouBar listens for a moment only when you blow on the coffee mug: it measures how loud, never records.</string>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

# Signed with a fixed self-signed identity (made once, 2026-10-21, kept in its own keychain on Ahmad's Mac), so
# every build has the same designated requirement and macOS remembers the permissions she granted (Documents,
# Calendar, Safari...) across updates. An ad-hoc signature changes with every build, so each update looked like a
# new app and asked again. Without the keychain (another Mac), it falls back to ad-hoc and says so.
SIGN_DIR="$HOME/.config/loulou-signing"
SIGN_KC="$HOME/Library/Keychains/loulou-signing.keychain-db"
SIGN_ID="4D6CDD609A0571520EDB643AAC8F41D42D76638D"     # SHA-1 of the "LoulouBar Signing" certificate
if [ -f "$SIGN_KC" ] && [ -f "$SIGN_DIR/keychain-password" ]; then
  echo "signing as LoulouBar Signing..."
  security unlock-keychain -p "$(cat "$SIGN_DIR/keychain-password")" "$SIGN_KC"
  codesign --force --deep --keychain "$SIGN_KC" --sign "$SIGN_ID" "$BUNDLE"
else
  echo "WARNING: no LoulouBar signing keychain here; ad-hoc signing (her Mac will ask for permissions again)"
  codesign --force --deep --sign - "$BUNDLE"
fi
codesign -dv "$BUNDLE" 2>&1 | grep -E "^(Identifier|Authority|Signature)=" | head -3
codesign -d -r- "$BUNDLE" 2>&1 | tail -1
echo "built: $(pwd)/$BUNDLE  (version $VERSION)"
