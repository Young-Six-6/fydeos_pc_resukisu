#!/usr/bin/env bash
# Install the Manager APK bundled with the active LSPosed module and invoke its action.
set -Eeuo pipefail
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
export PATH
BACKUP=/mnt/stateful_partition/pc-lsposed-migration-20261006
LOG=$BACKUP/install-manager-final.log
STATE=$BACKUP/manager-before-install.txt
EXPECTED_SHA256=55074c31d27d3147986d2458a994daaf9ea1035525eebbcd52f8db3748c0ae89
EXPECTED_VERSION=7639
grep -qx 'CHROMEOS_RELEASE_BOARD=amd64-fydeos_iris-com' /etc/lsb-release || { echo 'ERROR: wrong board'; exit 2; }
grep -qF '#33 ' /proc/version || { echo 'ERROR: expected #33 kernel'; exit 3; }
IPID=''
for attempt in $(seq 1 60); do
  IPID=''
  for proc in /proc/[0-9]*; do
    pid=${proc##*/}
    [ -x "$proc/root/system/bin/cmd" ] && [ -d "$proc/root/data/adb" ] && [ "$(cat "$proc/comm" 2>/dev/null || true)" = init ] || continue
    args=$(tr '\0' ' ' < "$proc/cmdline" 2>/dev/null || true)
    if [ "${args#*/system/bin/init second_stage}" != "$args" ]; then IPID=$pid; break; fi
  done
  [ -n "$IPID" ] && [ "$(nsenter -t "$IPID" -m -p -U -n --root -- /system/bin/getprop sys.boot_completed 2>/dev/null)" = 1 ] && break
  sleep 2
done
[ -n "$IPID" ] || { echo 'ERROR: ARC init unavailable'; exit 4; }
arc() { nsenter -t "$IPID" -m -p -U -n --root -- /system/bin/sh -c "$1"; }
[ "$(arc '/system/bin/getprop sys.boot_completed')" = 1 ] || { echo 'ERROR: ARC has not completed boot'; exit 5; }
module_version=$(arc 'sed -n "s/^version=//p" /data/adb/modules/zygisk_lsposed/module.prop')
[ "$module_version" = 'v2.0.1 (7639)' ] || { echo "ERROR: active LSPosed module is $module_version"; exit 6; }
apk_sha=$(arc 'sha256sum /data/adb/modules/zygisk_lsposed/manager.apk | cut -d " " -f 1')
[ "$apk_sha" = "$EXPECTED_SHA256" ] || { echo "ERROR: bundled Manager APK hash mismatch: $apk_sha"; exit 7; }
[ -f "$BACKUP/rollback.tar.gz" ] || { echo 'ERROR: rollback backup missing'; exit 8; }
if [ ! -e "$STATE" ]; then
  prior_uid=$(arc '/system/bin/cmd package list packages -U 2>/dev/null | grep "^package:org\.lsposed\.manager " | sed "s/.*uid://"' || true)
  prior_version=$(arc '/system/bin/dumpsys package org.lsposed.manager 2>/dev/null | grep -m1 -o "versionCode=[0-9]*" | cut -d = -f 2' || true)
  prior_sha=''
  if [ -n "$prior_uid" ]; then
    prior_path=$(arc '/system/bin/dumpsys package org.lsposed.manager 2>/dev/null | sed -n "s/.*codePath=//p" | head -1' || true)
    [ -z "$prior_path" ] || prior_sha=$(arc "sha256sum '$prior_path/base.apk' 2>/dev/null | cut -d ' ' -f 1" || true)
  fi
  if [ -n "$prior_version" ] && [ "$prior_version" != 7024 ] && [ "$prior_version" != "$EXPECTED_VERSION" ]; then echo "ERROR: unexpected pre-install Manager version $prior_version"; exit 9; fi
  umask 077
  printf 'recorded_at=%s\nmanager_uid=%s\nmanager_version=%s\nmanager_base_sha256=%s\n' "$(date -Is)" "${prior_uid:-absent}" "${prior_version:-absent}" "${prior_sha:-absent}" > "$STATE"
fi
exec > >(tee -a "$LOG") 2>&1
echo "=== PC Iris LSPosed Manager install $(date -Is) arc_init=$IPID ==="
echo "lsposed=$module_version bundled_manager_sha256=$apk_sha"
cat "$STATE"
uid=$(arc '/system/bin/cmd package list packages -U 2>/dev/null | grep "^package:org\.lsposed\.manager " | sed "s/.*uid://"' || true)
version=$(arc '/system/bin/dumpsys package org.lsposed.manager 2>/dev/null | grep -m1 -o "versionCode=[0-9]*" | cut -d = -f 2' || true)
installed_sha=''
if [ -n "$uid" ]; then
  path=$(arc '/system/bin/dumpsys package org.lsposed.manager 2>/dev/null | sed -n "s/.*codePath=//p" | head -1' || true)
  [ -z "$path" ] || installed_sha=$(arc "sha256sum '$path/base.apk' 2>/dev/null | cut -d ' ' -f 1" || true)
fi
if [ -z "$uid" ]; then
  echo 'Manager package absent; installing module-bundled APK'
  arc '/system/bin/cmd package install -r /data/adb/modules/zygisk_lsposed/manager.apk'
elif [ "$version" = "$EXPECTED_VERSION" ] && [ "$installed_sha" = "$EXPECTED_SHA256" ]; then
  echo "Manager already matches module APK uid=$uid"
elif [ "$version" = 7024 ]; then
  echo "Updating known Manager 7024 to bundled version $EXPECTED_VERSION"
  arc '/system/bin/cmd package install -r /data/adb/modules/zygisk_lsposed/manager.apk'
else
  echo "ERROR: installed Manager differs from baseline (uid=$uid version=$version sha256=$installed_sha)"; exit 10
fi
uid=$(arc '/system/bin/cmd package list packages -U 2>/dev/null | grep "^package:org\.lsposed\.manager " | sed "s/.*uid://"' || true)
version=$(arc '/system/bin/dumpsys package org.lsposed.manager 2>/dev/null | grep -m1 -o "versionCode=[0-9]*" | cut -d = -f 2' || true)
path=$(arc '/system/bin/dumpsys package org.lsposed.manager 2>/dev/null | sed -n "s/.*codePath=//p" | head -1' || true)
installed_sha=$(arc "sha256sum '$path/base.apk' 2>/dev/null | cut -d ' ' -f 1" || true)
[ -n "$uid" ] && [ "$version" = "$EXPECTED_VERSION" ] && [ "$installed_sha" = "$EXPECTED_SHA256" ] || { echo "ERROR: post-install identity mismatch uid=$uid version=$version sha256=$installed_sha"; exit 11; }
echo "installed_manager_uid=$uid version=$version sha256=$installed_sha"
echo '=== wait for Zygisk Next and LSPosed injection ==='
ZN_READY=0
ZN=
for attempt in $(seq 1 120); do
  ZN=$(arc '/data/adb/modules/zygisksu/bin/zygiskd64 status 2>&1' || true)
  if echo "$ZN" | grep -q 'inject_state:1' && echo "$ZN" | grep -q 'modules64:.*zygisk_lsposed' && echo "$ZN" | grep -q 'modules_with_issue:0'; then ZN_READY=1; break; fi
  if [ $((attempt % 6)) -eq 0 ]; then echo "waiting for Zygisk Next injection ($attempt/120)"; fi
  sleep 5
done
[ "$ZN_READY" = 1 ] || { echo "$ZN"; echo 'ERROR: Zygisk Next did not load LSPosed within 10 minutes'; exit 12; }
echo "$ZN"
echo '=== invoke the module action ==='
arc '/system/bin/sh /data/adb/modules/zygisk_lsposed/action.sh'
sleep 5
echo '=== Manager process and activity ==='
arc '/system/bin/ps -A | grep -E "org\.lsposed\.manager" || true'
ACTIVITY=$(arc '/system/bin/dumpsys activity activities | grep -E "topResumedActivity=ActivityRecord.*org\.lsposed\.manager|mResumedActivity.*org\.lsposed\.manager|Resumed: ActivityRecord.*org\.lsposed\.manager" | head -5' || true)
echo "$ACTIVITY"
echo "$ACTIVITY" | grep -q 'org.lsposed.manager'
CRASHES=$(arc '/system/bin/logcat -d -t 2500 2>/dev/null | grep -E "Unknown ISA|Fatal signal.*lsposed.manager|SIGSEGV.*lsposed.manager|FATAL EXCEPTION.*lsposed.manager" | tail -20' || true)
if [ -n "$CRASHES" ]; then echo "$CRASHES"; echo 'ERROR: Manager crash detected'; exit 12; fi
echo '=== current Zygisk Next status (recorded independently) ==='
arc '/data/adb/modules/zygisksu/bin/zygiskd64 status 2>&1 || true'
echo 'LSPOSED_IRIS_MANAGER_PACKAGE_AND_LAUNCH_OK'

