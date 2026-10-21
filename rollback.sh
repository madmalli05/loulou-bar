#!/bin/bash
# rollback.sh - switch LoulouBar to any archived version.
# Needs no compiler: these are prebuilt bundles.
#
#   bash rollback.sh           list available versions
#   bash rollback.sh 1.0       install that version

REL="$HOME/Documents/loulou/releases"
PLIST="$HOME/Library/LaunchAgents/ca.loulou.touchbar.plist"

current() {
  /usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" \
    /Applications/LoulouBar.app/Contents/Info.plist 2>/dev/null || echo "none"
}

if [ -z "$1" ]; then
  echo "currently installed: v$(current)"
  echo
  echo "available versions:"
  ls -1 "$REL"/LoulouBar-v*.tar.gz 2>/dev/null \
    | sed 's|.*/LoulouBar-v||; s|\.tar\.gz$||' | sed 's/^/  /' || echo "  (none)"
  echo
  echo "usage: bash rollback.sh <version>"
  exit 0
fi

V="$1"
ARCHIVE="$REL/LoulouBar-v$V.tar.gz"
[ -f "$ARCHIVE" ] || { echo "no such version: $V"; exit 1; }

echo "==> stopping"
launchctl unload "$PLIST" 2>/dev/null
pkill -f LoulouBar 2>/dev/null
sleep 1

echo "==> installing v$V"
rm -rf /Applications/LoulouBar.app
tar -xzf "$ARCHIVE" -C /Applications/
chmod +x /Applications/LoulouBar.app/Contents/MacOS/LoulouBar

echo "==> restarting ControlStrip"
# Safety net: swapping a binary that injects a Control Strip item can leave
# ControlStrip wedged (brightness/volume/Siri all vanish). Restarting it is
# harmless and respawns in ~2s.
pkill -x ControlStrip 2>/dev/null
sleep 2

echo "==> starting"
launchctl load "$PLIST" 2>/dev/null
sleep 2
pgrep -q LoulouBar && echo "running v$(current)" || echo "!! did not start"
