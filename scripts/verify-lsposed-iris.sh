#!/usr/bin/env bash
set -Eeuo pipefail
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
export PATH
BACKUP=/mnt/stateful_partition/pc-lsposed-migration-20261006
LOG=$BACKUP/final-lsposed-verification-v4.log
EXPECTED_MANAGER=55074c31d27d3147986d2458a994daaf9ea1035525eebbcd52f8db3748c0ae89
grep -qx 'CHROMEOS_RELEASE_BOARD=amd64-fydeos_iris-com' /etc/lsb-release
grep -qF '#33 ' /proc/version
IPID=''
for proc in /proc/[0-9]*; do
  pid=${proc##*/}
  [ -x "$proc/root/system/bin/cmd" ] && [ -d "$proc/root/data/adb" ] && [ "$(cat "$proc/comm" 2>/dev/null || true)" = init ] || continue
  args=$(tr '\0' ' ' < "$proc/cmdline" 2>/dev/null || true)
  if [ "${args#*/system/bin/init second_stage}" != "$args" ]; then IPID=$pid; break; fi
done
[ -n "$IPID" ]
arc() { nsenter -t "$IPID" -m -p -U -n --root -- /system/bin/sh -c "$1"; }
[ "$(arc '/system/bin/getprop sys.boot_completed')" = 1 ]
[ ! -e "$LOG" ] || { echo "ERROR: final log exists: $LOG"; exit 1; }
exec > >(tee "$LOG") 2>&1
echo "=== final LSPosed Iris verification $(date -Is) kernel=$(uname -v) arc_init=$IPID ==="
MODULE=$(arc 'sed -n "s/^version=//p" /data/adb/modules/zygisk_lsposed/module.prop')
[ "$MODULE" = 'v2.0.1 (7639)' ]
echo "lsposed_module=$MODULE"
MANAGER_UID=$(arc '/system/bin/cmd package list packages -U 2>/dev/null | grep "^package:org\.lsposed\.manager " | sed "s/.*uid://"')
VERSION=$(arc '/system/bin/dumpsys package org.lsposed.manager 2>/dev/null | grep -m1 -o "versionCode=[0-9]*" | cut -d = -f 2')
CODEPATH=$(arc '/system/bin/dumpsys package org.lsposed.manager 2>/dev/null | sed -n "s/.*codePath=//p" | head -1')
INSTALLED_SHA=$(arc "/system/bin/sha256sum '$CODEPATH/base.apk' | cut -d ' ' -f 1")
BUNDLED_SHA=$(arc '/system/bin/sha256sum /data/adb/modules/zygisk_lsposed/manager.apk | cut -d " " -f 1')
[ -n "$MANAGER_UID" ] && [ "$VERSION" = 7639 ] && [ "$INSTALLED_SHA" = "$EXPECTED_MANAGER" ] && [ "$BUNDLED_SHA" = "$EXPECTED_MANAGER" ] && [ "$INSTALLED_SHA" = "$BUNDLED_SHA" ]
echo "manager_package=org.lsposed.manager uid=$MANAGER_UID version_code=$VERSION installed_sha256=$INSTALLED_SHA bundled_sha256=$BUNDLED_SHA"
ZN=$(arc '/data/adb/modules/zygisksu/bin/zygiskd64 status 2>&1')
echo "$ZN"
echo "$ZN" | grep -q 'inject_state:1'
echo "$ZN" | grep -q 'modules_with_issue:0'
echo "$ZN" | grep -q 'modules64:.*zygisk_lsposed'
[ "$(arc 'cat /data/adb/zygisksu/memory_type' | tr -d '\r\n')" = 1 ]
PROCS=$(arc '/system/bin/ps -A | grep -E "lspd|zygiskd64-zygisk_lsposed" || true')
echo "$PROCS"
echo "$PROCS" | grep -q 'lspd'
echo 'manager_app_is_installed_and_matches_bundled_apk=yes'
echo 'manager_validation=installed_package_matches_module_apk'
echo 'LSPOSED_IRIS_RUNTIME_STATE_OK'


