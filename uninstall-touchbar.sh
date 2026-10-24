#!/bin/bash
# uninstall-touchbar.sh — completely remove any Touch Bar customisation app.
# Run this to put the Touch Bar back to stock macOS behaviour.
# Nothing here touches system files; these apps are ordinary user apps.
#
# Usage:  bash uninstall-touchbar.sh          (show what WOULD be removed)
#         bash uninstall-touchbar.sh --yes    (actually remove)

DRY=1
[ "$1" = "--yes" ] && DRY=0
[ $DRY -eq 1 ] && echo ">>> DRY RUN — nothing will be deleted. Re-run with --yes to apply." && echo

# app name : bundle id
APPS="BetterTouchTool:com.hegenberg.BetterTouchTool
MTMR:com.toxblh.MTMR
Pock:com.pigigaldi.Pock
LoulouBar:ca.loulou.touchbar"

rm_path() {
  [ -e "$1" ] || return
  if [ $DRY -eq 1 ]; then echo "    would remove: $1"
  else rm -rf "$1" && echo "    removed: $1"; fi
}

# LoulouBar also installs a login agent -- remove it first so it cannot respawn
LB_PLIST="$HOME/Library/LaunchAgents/ca.loulou.touchbar.plist"
if [ -e "$LB_PLIST" ]; then
  echo "== LoulouBar login agent"
  if [ $DRY -eq 1 ]; then
    echo "    would unload and remove: $LB_PLIST"
  else
    launchctl unload "$LB_PLIST" 2>/dev/null || true
    rm -f "$LB_PLIST" && echo "    removed: $LB_PLIST"
    pkill -f LoulouBar 2>/dev/null || true
  fi
  echo
fi

# ...then its update watchdog (a permanent login item of its own, src/Updater.swift), so it cannot start again at
# the next login. After the agent: a LoulouBar that KeepAlive started again would register the watchdog again.
WD_LABEL="ca.loulou.touchbar.update-watchdog"
WD_PLIST="$HOME/Library/LaunchAgents/$WD_LABEL.plist"
if [ -e "$WD_PLIST" ] || launchctl print "gui/$(id -u)/$WD_LABEL" >/dev/null 2>&1; then
  echo "== LoulouBar update watchdog"
  if [ $DRY -eq 1 ]; then
    echo "    would boot out: gui/$(id -u)/$WD_LABEL"
    [ -e "$WD_PLIST" ] && echo "    would remove: $WD_PLIST"
  else
    launchctl bootout "gui/$(id -u)/$WD_LABEL" 2>/dev/null || true
    echo "    booted out: gui/$(id -u)/$WD_LABEL"
    if [ -e "$WD_PLIST" ]; then rm -f "$WD_PLIST" && echo "    removed: $WD_PLIST"; fi
  fi
  echo
fi

echo "$APPS" | while IFS=: read -r APP BID; do
  [ -z "$APP" ] && continue
  FOUND=0
  [ -d "/Applications/$APP.app" ] && FOUND=1
  [ -d "$HOME/Library/Application Support/$APP" ] && FOUND=1
  [ $FOUND -eq 0 ] && continue

  echo "== $APP ($BID)"

  # 1. quit it
  if [ $DRY -eq 1 ]; then echo "    would quit $APP"
  else osascript -e "tell application \"$APP\" to quit" 2>/dev/null
       sleep 1; pkill -f "$APP" 2>/dev/null; fi

  # 2. the app itself
  rm_path "/Applications/$APP.app"

  # 3. its data
  rm_path "$HOME/Library/Application Support/$APP"
  rm_path "$HOME/Library/Preferences/$BID.plist"
  rm_path "$HOME/Library/Caches/$BID"
  rm_path "$HOME/Library/Saved Application State/$BID.savedState"
  rm_path "$HOME/Library/HTTPStorages/$BID"
  rm_path "$HOME/Library/LaunchAgents/$BID.plist"

  # 4. revoke the permissions it was granted
  if [ $DRY -eq 1 ]; then echo "    would revoke Accessibility + Input Monitoring for $BID"
  else tccutil reset Accessibility "$BID" 2>/dev/null
       tccutil reset ListenEvent   "$BID" 2>/dev/null
       tccutil reset ScreenCapture "$BID" 2>/dev/null
       echo "    permissions revoked"; fi
done

echo
echo "== restoring stock Touch Bar behaviour"
if [ $DRY -eq 1 ]; then
  echo "    would reset com.apple.touchbar.agent + restart TouchBarServer"
else
  defaults delete com.apple.touchbar.agent 2>/dev/null
  pkill -f TouchBarServer 2>/dev/null
  pkill -f ControlStrip 2>/dev/null
  echo "    TouchBarServer restarted — Touch Bar is back to stock"
fi

echo
echo "Done. Also check System Settings > Login Items and remove any leftover entry."
