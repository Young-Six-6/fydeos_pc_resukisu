#!/usr/bin/env bash
set -Eeuo pipefail
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
export PATH
BACKUP=/mnt/stateful_partition/pc-lsposed-migration-20261006
LOG=$BACKUP/pre-reboot-verify-final.log
grep -qx 'CHROMEOS_RELEASE_BOARD=amd64-fydeos_iris-com' /etc/lsb-release
grep -qF '#33 ' /proc/version
grep -q 'PRE_REBOOT_VERIFIED_OK' "$LOG"
[ -s "$BACKUP/rollback.tar.gz" ]
echo "Rebooting Iris for LSPosed v2.0.1 module activation at $(date -Is)"
sync
( sleep 3; /sbin/reboot ) >/dev/null 2>&1 </dev/null &
echo 'REBOOT_REQUESTED'
