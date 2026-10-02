#!/usr/bin/env bash
set -Eeuo pipefail
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
export PATH
BACKUP=/mnt/stateful_partition/pc-lsposed-migration-20261006
LOG=$BACKUP/post-reboot-module-verify-final.log
EXPECTED_MANAGER=55074c31d27d3147986d2458a994daaf9ea1035525eebbcd52f8db3748c0ae89
grep -qx 'CHROMEOS_RELEASE_BOARD=amd64-fydeos_iris-com' /etc/lsb-release
grep -qF '#33 ' /proc/version
IPID=''
for attempt in $(seq 1 120); do
  IPID=''
  for proc in /proc/[0-9]*; do
    pid=${proc##*/}
    [ -x "$proc/root/system/bin/cmd" ] && [ -d "$proc/root/data/adb" ] && [ "$(cat "$proc/comm" 2>/dev/null || true)" = init ] || continue
    args=$(tr '\0' ' ' < "$proc/cmdline" 2>/dev/null || true)
    if [ "${args#*/system/bin/init second_stage}" != "$args" ]; then IPID=$pid; break; fi
  done
  [ -n "$IPID" ] && [ "$(nsenter -t "$IPID" -m -p -U -n --root -- /system/bin/getprop sys.boot_completed 2>/dev/null)" = 1 ] && break
  sleep 5
done
[ -n "$IPID" ] || { echo 'ERROR: ARC init did not appear'; exit 2; }
arc() { nsenter -t "$IPID" -m -p -U -n --root -- /system/bin/sh -c "$1"; }
[ "$(arc '/system/bin/getprop sys.boot_completed')" = 1 ] || { echo 'ERROR: ARC boot incomplete'; exit 3; }
[ ! -e "$LOG" ] || { echo "ERROR: log exists $LOG"; exit 4; }
exec > >(tee "$LOG") 2>&1
echo "=== after reboot module verify $(date -Is) kernel=$(uname -v) arc_init=$IPID ==="
version=$(arc 'sed -n "s/^version=//p" /data/adb/modules/zygisk_lsposed/module.prop')
[ "$version" = 'v2.0.1 (7639)' ] || { echo "ERROR: active module version=$version"; exit 5; }
apk_sha=$(arc 'sha256sum /data/adb/modules/zygisk_lsposed/manager.apk | cut -d " " -f 1')
[ "$apk_sha" = "$EXPECTED_MANAGER" ] || { echo "ERROR: bundled Manager APK hash=$apk_sha"; exit 6; }
[ ! -e /proc/$IPID/root/data/adb/modules/zygisk_lsposed/disable ] || { echo 'ERROR: LSPosed module disabled'; exit 7; }
ZN=''
ZN_READY=0
for attempt in $(seq 1 120); do
  ZN=$(arc '/data/adb/modules/zygisksu/bin/zygiskd64 status 2>&1' || true)
  if echo "$ZN" | grep -q 'inject_state:1' && echo "$ZN" | grep -q 'modules64:.*zygisk_lsposed' && echo "$ZN" | grep -q 'modules_with_issue:0'; then ZN_READY=1; break; fi
  if [ $((attempt % 12)) -eq 0 ]; then echo "waiting for Zygisk Next and LSPosed ($attempt/120)"; fi
  sleep 5
done
[ "$ZN_READY" = 1 ] || { echo "$ZN"; echo 'ERROR: Zygisk Next did not load LSPosed within 10 minutes'; exit 8; }
echo "$ZN"
[ "$(arc 'cat /data/adb/zygisksu/memory_type' | tr -d '\r\n')" = 1 ]
arc '/system/bin/ps -A | grep -E "lspd|zygiskd64-zygisk_lsposed" || true'
manager=$(arc '/system/bin/cmd package list packages -U 2>/dev/null | grep "^package:org\.lsposed\.manager " || true')
echo "manager_before_explicit_registration=${manager:-absent}"
echo "active_lsposed=$version bundled_manager_sha256=$apk_sha"
echo 'LSPOSED_MODULE_BOOT_OK'
