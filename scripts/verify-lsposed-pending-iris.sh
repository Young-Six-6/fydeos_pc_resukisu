#!/usr/bin/env bash
set -Eeuo pipefail
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
export PATH
BACKUP=/mnt/stateful_partition/pc-lsposed-migration-20261006
LOG=$BACKUP/pre-reboot-verify-final.log
EXPECTED_ZIP=63185a9d8fbb887f17628a7d9bd7078b840c887d8a2e832c94fd06611efcb3e1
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
[ ! -e "$LOG" ] || { echo "ERROR: verify log already exists: $LOG"; exit 1; }
exec > >(tee "$LOG") 2>&1
echo "=== pre reboot verify $(date -Is) kernel=$(uname -v) arc_init=$IPID ==="
(cd "$BACKUP" && sha256sum -c SHA256SUMS)
[ "$(sha256sum "$BACKUP/LSPosed-v2.0.1-7639-release.zip" | cut -d ' ' -f 1)" = "$EXPECTED_ZIP" ]
[ "$(arc 'sed -n "s/^version=//p" /data/adb/modules_update/zygisk_lsposed/module.prop')" = 'v2.0.1 (7639)' ]
[ "$(arc 'sha256sum /data/adb/modules_update/zygisk_lsposed/manager.apk | cut -d " " -f 1')" = "$EXPECTED_MANAGER" ]
[ "$(arc 'cat /data/adb/zygisksu/memory_type' | tr -d '\r\n')" = 1 ]
ZN=$(arc '/data/adb/modules/zygisksu/bin/zygiskd64 status 2>&1')
echo "$ZN"
echo "$ZN" | grep -q 'inject_state:1'
echo "$ZN" | grep -q 'modules_with_issue:0'
manager_version=$(arc 'dumpsys package org.lsposed.manager 2>/dev/null | grep -m1 -o "versionCode=[0-9]*" | cut -d = -f 2' || true)
if [ -n "$manager_version" ] && [ "$manager_version" != 7024 ]; then echo "ERROR unexpected pre-reboot Manager $manager_version"; exit 2; fi
echo "manager_before_reboot=${manager_version:-absent}"
echo "module_update=v2.0.1 (7639) manager_apk_sha256=$EXPECTED_MANAGER"
echo 'PRE_REBOOT_VERIFIED_OK'
