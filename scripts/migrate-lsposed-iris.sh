#!/usr/bin/env bash
# Stage the VMware-verified LSPosed v2.0.1 module on the Iris ARC instance.
# This script does not reboot; inspect the staged version, then reboot once.
set -Eeuo pipefail
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
export PATH
ZIP=${1:-/mnt/stateful_partition/pc-lsposed-migration-20261006/LSPosed-v2.0.1-7639-release.zip}
BACKUP=/mnt/stateful_partition/pc-lsposed-migration-20261006
LOG=$BACKUP/install-module-retry.log
EXPECTED_SHA256=63185a9d8fbb887f17628a7d9bd7078b840c887d8a2e832c94fd06611efcb3e1
[ "$(id -u)" = 0 ] || { echo 'ERROR: run as root'; exit 2; }
grep -qx 'CHROMEOS_RELEASE_BOARD=amd64-fydeos_iris-com' /etc/lsb-release || { echo 'ERROR: this is not the amd64-fydeos_iris-com board'; exit 3; }
[ "$(uname -r)" = 6.12.54-01180-gb4e10020ba49-dirty ] || { echo 'ERROR: kernel build differs from the verified Iris deployment'; exit 4; }
grep -qF '#33 ' /proc/version || { echo 'ERROR: verified #33 kernel is not active'; exit 5; }
[ -s "$BACKUP/rollback.tar.gz" ] && [ -s "$BACKUP/prechange.txt" ] || { echo 'ERROR: rollback baseline is missing'; exit 6; }
[ -s "$ZIP" ] || { echo "ERROR: module archive is missing: $ZIP"; exit 7; }
actual=$(sha256sum "$ZIP" | cut -d ' ' -f 1)
[ "$actual" = "$EXPECTED_SHA256" ] || { echo "ERROR: module archive hash mismatch: $actual"; exit 8; }
STAGED_ZIP=$BACKUP/LSPosed-v2.0.1-7639-release.zip
if [ "$ZIP" != "$STAGED_ZIP" ]; then install -m 0644 "$ZIP" "$STAGED_ZIP"; fi
ZIP=$STAGED_ZIP
IPID=''
for proc in /proc/[0-9]*; do
  pid=${proc##*/}
  [ -x "$proc/root/system/bin/cmd" ] && [ -d "$proc/root/data/adb" ] && [ "$(cat "$proc/comm" 2>/dev/null || true)" = init ] || continue
  args=$(tr '\0' ' ' < "$proc/cmdline" 2>/dev/null || true)
  if [ "${args#*/system/bin/init second_stage}" != "$args" ]; then IPID=$pid; break; fi
done
[ -n "$IPID" ] || { echo 'ERROR: ARC init not found'; exit 9; }
ARCROOT=/proc/$IPID/root
arc() { nsenter -t "$IPID" -m -p -U -n --root -- /system/bin/sh -c "$1"; }
module_version=$(arc 'sed -n "s/^version=//p" /data/adb/modules/zygisk_lsposed/module.prop')
[ "$module_version" = 'v2.0.3 (7716)' ] || { echo "ERROR: expected current LSPosed v2.0.3, found $module_version"; exit 10; }
manager_version=$(arc 'dumpsys package org.lsposed.manager 2>/dev/null | grep -m1 -o "versionCode=[0-9]*" | cut -d = -f 2' || true)
if [ -n "$manager_version" ] && [ "$manager_version" != 7024 ]; then echo "ERROR: unexpected installed Manager version $manager_version"; exit 11; fi
memory_type=$(arc 'cat /data/adb/zygisksu/memory_type' | tr -d '\r\n')
[ "$memory_type" = 1 ] || { echo "ERROR: memory_type changed to $memory_type; expected 1"; exit 12; }
zn_status=$(arc '/data/adb/modules/zygisksu/bin/zygiskd64 status 2>&1')
echo "$zn_status" | grep -q 'inject_state:1' || { echo 'ERROR: Zygisk Next injection is unhealthy'; echo "$zn_status"; exit 13; }
[ ! -e "$LOG" ] || { echo "ERROR: install log already exists: $LOG"; exit 14; }
exec > >(tee -a "$LOG") 2>&1
echo "=== PC Iris LSPosed module migration $(date -Is) ==="
echo "arc_init_pid=$IPID source=$ZIP sha256=$actual"
echo "before module=$module_version manager=${manager_version:-absent} memory_type=$memory_type"
install -m 0644 "$ZIP" "$ARCROOT/data/local/tmp/LSPosed-v2.0.1-7639-release.zip"
echo '=== ksud module install ==='
arc '/data/adb/ksud module install /data/local/tmp/LSPosed-v2.0.1-7639-release.zip'
PENDING=$(arc 'if [ -f /data/adb/modules_update/zygisk_lsposed/module.prop ]; then echo /data/adb/modules_update/zygisk_lsposed/module.prop; elif [ -f /data/adb/modules/zygisk_lsposed/module.prop ]; then echo /data/adb/modules/zygisk_lsposed/module.prop; fi')
[ -n "$PENDING" ] || { echo 'ERROR: module.prop not found after ksud install'; exit 15; }
NEW_VERSION=$(arc "sed -n 's/^version=//p' '$PENDING'")
[ "$NEW_VERSION" = 'v2.0.1 (7639)' ] || { echo "ERROR: staged module is $NEW_VERSION at $PENDING"; exit 16; }
echo "staged_module=$PENDING version=$NEW_VERSION"
echo 'reboot_required=yes (script did not reboot)'
sync
printf 'LSPOSED_MODULE_STAGED_OK sha256=%s version=%s\n' "$actual" "$NEW_VERSION"

