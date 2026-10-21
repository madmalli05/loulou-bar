#!/bin/bash
# Installs LoulouBar to /Applications and starts it at login.
# Undo with uninstall-touchbar.sh --yes
set -e
APP="LoulouBar"
PLIST="$HOME/Library/LaunchAgents/ca.loulou.touchbar.plist"

echo "==> installing to /Applications"
rm -rf "/Applications/$APP.app"
cp -R "$HOME/$APP.app" "/Applications/$APP.app"
rm -rf "$HOME/$APP.app"

echo "==> creating login agent"
mkdir -p "$HOME/Library/LaunchAgents"
cat > "$PLIST" <<PLISTEOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>ca.loulou.touchbar</string>
  <key>ProgramArguments</key>
  <array>
    <string>/Applications/$APP.app/Contents/MacOS/$APP</string>
    <string>--placement</string><string>0</string>
    <string>--greet-seconds</string><string>6</string>
  </array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>ProcessType</key><string>Interactive</string>
</dict>
</plist>
PLISTEOF

echo "==> loading"
launchctl unload "$PLIST" 2>/dev/null || true
pkill -f LoulouBar 2>/dev/null || true
sleep 1
launchctl load "$PLIST"
sleep 3
echo "==> running:"; pgrep -l LoulouBar || echo "!! not running"
