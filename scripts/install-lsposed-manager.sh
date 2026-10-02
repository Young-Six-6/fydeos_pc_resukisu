#!/usr/bin/env bash
# Register the Manager bundled with the active LSPosed module and open it.
set -Eeuo pipefail
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
export PATH

[ "$(id -u)" = 0 ] || { echo 'ERROR: run as root'; exit 2; }
grep -Eq '^CHROMEOS_RELEASE_BOARD=amd64-fydeos_(iris|apu)-com$' /etc/lsb-release || { echo 'ERROR: this script supports the FydeOS PC Iris/APU boards'; exit 3; }
[ "$(uname -r)" = '6.12.54-01180-gb4e10020ba49-dirty' ] || { echo 'ERROR: this script targets the PC kernel in this package'; exit 4; }

LOG="/mnt/stateful_partition/lsposed-manager-install-$(date +%Y%m%d-%H%M%S).log"
exec > >(tee -a "$LOG") 2>&1
echo "=== LSPosed Manager registration $(date -Is) ==="

find_arc_init() {
  for proc in /proc/[0-9]*; do
    pid=${proc##*/}
    [ -x "$proc/root/system/bin/cmd" ] && [ -d "$proc/root/data/adb" ] && [ "$(cat "$proc/comm" 2>/dev/null || true)" = init ] || continue
    args=$(tr '\0' ' ' < "$proc/cmdline" 2>/dev/null || true)
    case "$args" in *'/system/bin/init second_stage'*) echo "$pid"; return 0 ;; esac
  done
  return 1
}

IPID=''
for attempt in $(seq 1 120); do
  IPID=$(find_arc_init || true)
  if [ -n "$IPID" ] && [ "$(nsenter -t "$IPID" -m -p -U -n --root -- /system/bin/getprop sys.boot_completed 2>/dev/null || true)" = 1 ]; then break; fi
  IPID=''
  if [ $((attempt % 12)) -eq 0 ]; then echo "waiting for Android boot ($attempt/120)"; fi
  sleep 5
done
[ -n "$IPID" ] || { echo 'ERROR: Android ARC did not finish boot within 10 minutes'; exit 5; }
arc() { nsenter -t "$IPID" -m -p -U -n --root -- /system/bin/sh -c "$1"; }

MODULE=/data/adb/modules/zygisk_lsposed
VERSION=$(arc "sed -n 's/^version=//p' '$MODULE/module.prop'" 2>/dev/null || true)
[ -n "$VERSION" ] || { echo 'ERROR: active LSPosed module is missing'; exit 6; }
arc "[ ! -e '$MODULE/disable' ] && [ -s '$MODULE/manager.apk' ]" || { echo 'ERROR: LSPosed is disabled or its Manager APK is missing'; exit 7; }
APK_SHA=$(arc "sha256sum '$MODULE/manager.apk' | cut -d ' ' -f 1")
echo "active_lsposed=$VERSION bundled_manager_sha256=$APK_SHA arc_init=$IPID"

echo '=== wait for Zygisk Next injection ==='
ZN_READY=0
ZN=''
for attempt in $(seq 1 120); do
  ZN=$(arc '/data/adb/modules/zygisksu/bin/zygiskd64 status 2>&1' || true)
  if echo "$ZN" | grep -q 'inject_state:1' && echo "$ZN" | grep -q 'modules64:.*zygisk_lsposed' && echo "$ZN" | grep -q 'modules_with_issue:0'; then ZN_READY=1; break; fi
  if [ $((attempt % 12)) -eq 0 ]; then echo "waiting for Zygisk Next ($attempt/120)"; fi
  sleep 5
done
[ "$ZN_READY" = 1 ] || { echo "$ZN"; echo 'ERROR: Zygisk Next did not inject LSPosed within 10 minutes'; exit 8; }
echo "$ZN"

PACKAGE=org.lsposed.manager
UID_NOW=$(arc "/system/bin/cmd package list packages -U 2>/dev/null | grep '^package:$PACKAGE ' | sed 's/.*uid://'" || true)
VERSION_NOW=$(arc "/system/bin/dumpsys package '$PACKAGE' 2>/dev/null | grep -m1 -o 'versionCode=[0-9]*' | cut -d = -f 2" || true)
APK_PATH=$(arc "/system/bin/pm path '$PACKAGE' 2>/dev/null | sed -n 's/^package://p' | head -1" || true)
INSTALLED_SHA=''
[ -z "$APK_PATH" ] || INSTALLED_SHA=$(arc "sha256sum '$APK_PATH' 2>/dev/null | cut -d ' ' -f 1" || true)
if [ "$INSTALLED_SHA" != "$APK_SHA" ]; then
  echo "installing module-bundled Manager (existing uid=${UID_NOW:-absent}, version=${VERSION_NOW:-absent})"
  INSTALL_OUT=$(arc "/system/bin/cmd package install -r '$MODULE/manager.apk'" 2>&1 || true)
  echo "$INSTALL_OUT"
  echo "$INSTALL_OUT" | grep -q 'Success' || { echo 'ERROR: Android PackageManager did not install the bundled Manager'; exit 9; }
fi

UID_NOW=$(arc "/system/bin/cmd package list packages -U 2>/dev/null | grep '^package:$PACKAGE ' | sed 's/.*uid://'" || true)
VERSION_NOW=$(arc "/system/bin/dumpsys package '$PACKAGE' 2>/dev/null | grep -m1 -o 'versionCode=[0-9]*' | cut -d = -f 2" || true)
APK_PATH=$(arc "/system/bin/pm path '$PACKAGE' 2>/dev/null | sed -n 's/^package://p' | head -1" || true)
INSTALLED_SHA=$(arc "sha256sum '$APK_PATH' 2>/dev/null | cut -d ' ' -f 1" || true)
[ -n "$UID_NOW" ] && [ -n "$VERSION_NOW" ] && [ "$INSTALLED_SHA" = "$APK_SHA" ] || { echo 'ERROR: installed Manager identity does not match the active module APK'; exit 10; }
echo "manager_package=$PACKAGE uid=$UID_NOW version_code=$VERSION_NOW sha256=$INSTALLED_SHA"

echo '=== invoke LSPosed module action ==='
arc "/system/bin/sh '$MODULE/action.sh'"
ACTIVITY=''
for attempt in $(seq 1 12); do
  ACTIVITY=$(arc '/system/bin/dumpsys activity activities | grep -E "topResumedActivity=.*org\\.lsposed\\.manager|mResumedActivity=.*org\\.lsposed\\.manager" | head -5' || true)
  [ -n "$ACTIVITY" ] && break
  sleep 2
done
echo "$ACTIVITY"
echo "$ACTIVITY" | grep -q 'org.lsposed.manager' || { echo 'ERROR: module action did not open the Manager activity'; exit 11; }
echo 'LSPOSED_MANAGER_REGISTERED_AND_OPENED'
echo "log=$LOG"
