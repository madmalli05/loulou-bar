#!/bin/bash
# mac-check.sh — pre-purchase health report for a used Mac
# Usage:  bash mac-check.sh          (normal report)
#         bash mac-check.sh --stress (adds a 5-minute thermal/CPU stress test)

OUT="$HOME/Desktop/mac-report-$(date +%Y%m%d-%H%M).txt"
exec > >(tee "$OUT") 2>&1

hr() { echo; echo "=============================================================="; echo "  $1"; echo "=============================================================="; }

echo "Mac health report — generated $(date)"

hr "1. IDENTITY  (confirm model, RAM, serial)"
system_profiler SPHardwareDataType 2>/dev/null
echo "macOS: $(sw_vers -productVersion)  build $(sw_vers -buildVersion)"
echo "RAM bytes: $(sysctl -n hw.memsize)"
echo "Uptime: $(uptime)"

hr "2. LOCKS  <-- THE DEALBREAKER SECTION"
echo "--- Activation Lock ---"
system_profiler SPHardwareDataType 2>/dev/null | grep -i "activation lock" || echo "(not reported)"
echo
echo "--- MDM / DEP enrollment (must say No / not enrolled) ---"
profiles status -type enrollment 2>/dev/null || sudo profiles status -type enrollment 2>/dev/null
echo
echo "--- Installed configuration profiles (should be empty) ---"
profiles -P 2>/dev/null || sudo profiles -P 2>/dev/null
echo
echo "--- Find My / iCloud account on this machine ---"
defaults read MobileMeAccounts 2>/dev/null | grep -i -E "AccountID|LoggedIn" || echo "(no iCloud account signed in)"
echo
echo "--- System Integrity Protection ---"
csrutil status 2>/dev/null
echo
echo "--- Firmware / recovery lock (nvram) ---"
sudo nvram -p 2>/dev/null | grep -i -E "security|password|boot-args" || echo "(nothing unusual, or sudo declined)"

hr "3. BATTERY"
system_profiler SPPowerDataType 2>/dev/null | sed -n '1,60p'
echo
echo "--- Raw battery chemistry ---"
ioreg -r -c AppleSmartBattery 2>/dev/null | grep -E "\"(CycleCount|DesignCapacity|AppleRawMaxCapacity|NominalChargeCapacity|MaxCapacity|Temperature|PermanentFailureStatus|Serial)\"" 
echo
CYC=$(ioreg -r -c AppleSmartBattery 2>/dev/null | awk -F' = ' '/"CycleCount"/{print $2; exit}')
DES=$(ioreg -r -c AppleSmartBattery 2>/dev/null | awk -F' = ' '/"DesignCapacity"/{print $2; exit}')
NOM=$(ioreg -r -c AppleSmartBattery 2>/dev/null | awk -F' = ' '/"NominalChargeCapacity"/{print $2; exit}')
[ -n "$DES" ] && [ -n "$NOM" ] && echo ">>> Health: $NOM / $DES mAh = $(( NOM * 100 / DES ))%   Cycles: $CYC  (design life ~1000)"
echo
pmset -g batt

hr "4. STORAGE"
system_profiler SPNVMeDataType 2>/dev/null
echo "--- SMART status ---"
diskutil info disk0 2>/dev/null | grep -i -E "SMART|Solid State|Disk Size"
echo "--- Free space ---"
df -h / /System/Volumes/Data 2>/dev/null
echo
echo "(Optional, for SSD wear %: brew install smartmontools && sudo smartctl -a /dev/disk0)"
command -v smartctl >/dev/null && sudo smartctl -a /dev/disk0 2>/dev/null | grep -i -E "Percentage Used|Data Units Written|Power On Hours|Unsafe Shutdowns|Media Errors"

hr "5. CRASH & THERMAL HISTORY  (the hidden-problem section)"
echo "--- Kernel panics in the last 90 days ---"
find /Library/Logs/DiagnosticReports -name "*panic*" -mtime -90 2>/dev/null | tail -20
echo "(count: $(find /Library/Logs/DiagnosticReports -name '*panic*' -mtime -90 2>/dev/null | wc -l | tr -d ' '))"
echo
echo "--- Abnormal shutdown causes (look for -128, -20, -62, -108) ---"
pmset -g log 2>/dev/null | grep -i "shutdown cause" | tail -25 || echo "(none recorded)"
echo
echo "--- Current thermal state (0 = no throttling) ---"
pmset -g therm 2>/dev/null

hr "6. HARDWARE PRESENCE  (every part should be listed)"
echo "--- Display ---"; system_profiler SPDisplaysDataType 2>/dev/null
echo "--- Camera ---";  system_profiler SPCameraDataType 2>/dev/null
echo "--- Audio ---";   system_profiler SPAudioDataType 2>/dev/null | sed -n '1,40p'
echo "--- Bluetooth ---"; system_profiler SPBluetoothDataType 2>/dev/null | sed -n '1,25p'
echo "--- Wi-Fi ---";   system_profiler SPAirPortDataType 2>/dev/null | sed -n '1,30p'
echo "--- Thunderbolt / USB4 ports (should show 2 buses) ---"
system_profiler SPThunderboltDataType 2>/dev/null
echo "--- USB tree ---"; system_profiler SPUSBDataType 2>/dev/null | sed -n '1,40p'

hr "7. LEFTOVER SOFTWARE  (things the seller installed)"
echo "--- Third-party kernel extensions ---"
kmutil showloaded --list-only 2>/dev/null | grep -v "com.apple" || echo "(none)"
echo
echo "--- LaunchDaemons / LaunchAgents (non-Apple) ---"
ls -1 /Library/LaunchDaemons /Library/LaunchAgents "$HOME/Library/LaunchAgents" 2>/dev/null | grep -v "^com.apple" | grep -v "^$"
echo
echo "--- Non-App-Store applications ---"
ls -1 /Applications 2>/dev/null
echo
echo "--- FileVault ---"; fdesetup status 2>/dev/null
echo "--- Gatekeeper ---"; spctl --status 2>/dev/null
echo "--- Local user accounts ---"
dscl . list /Users 2>/dev/null | grep -v "^_" | grep -v -E "daemon|nobody|root"

if [ "$1" = "--stress" ]; then
hr "8. STRESS TEST  (5 minutes — fans will spin up, this is normal)"
  CORES=$(sysctl -n hw.ncpu)
  echo "Loading $CORES cores for 300 seconds..."
  for i in $(seq 1 "$CORES"); do yes > /dev/null & done
  for t in 60 120 180 240 300; do
    sleep 60
    echo "--- t=${t}s --- thermal: $(pmset -g therm 2>/dev/null | grep -i 'CPU_Speed_Limit' | tr -s ' ')"
    sudo powermetrics -n 1 -i 200 -s thermal 2>/dev/null | grep -i pressure
  done
  kill %$(jobs -p | wc -l) 2>/dev/null; pkill -x yes 2>/dev/null
  echo "Stress test complete. CPU_Speed_Limit should have stayed at 100."
fi

hr "REPORT SAVED"
echo "$OUT"
