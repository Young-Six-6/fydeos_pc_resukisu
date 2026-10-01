#!/usr/bin/env bash
set -Eeuo pipefail
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
test "$(id -u)" = 0
BACKUP=${1:-$(cat /mnt/stateful_partition/pc-resukisu-last-backup)}
case "$BACKUP" in /mnt/stateful_partition/pc-resukisu-backup-*) ;; *) exit 2 ;; esac
test -f "$BACKUP/COMPLETE"
source "$BACKUP/deployment.env"
case "$KREL" in 6.12.54-01180-gb4e10020ba49-dirty) ;; *) exit 2 ;; esac
case "$SLOT" in A|B) ;; *) exit 2 ;; esac
(cd "$BACKUP" && sha256sum -c SHA256SUMS)
MNT=$(mktemp -d /tmp/pc-restore-esp.XXXXXX)
trap 'umount "$MNT" 2>/dev/null || true; rmdir "$MNT"' EXIT
mount -o rw "$ESP_DEV" "$MNT"
test -d "$MNT/syslinux"
mount -o remount,rw /
RESTORE_LIST=$(mktemp /tmp/pc-original-modules.XXXXXX)
tar -tzf "$BACKUP/host-modules.tar.gz" | grep '\.ko$' | LC_ALL=C sort > "$RESTORE_LIST"
find "/lib/modules/$KREL" -type f -name '*.ko' -printf "lib/modules/$KREL/%P\n" | LC_ALL=C sort | comm -23 - "$RESTORE_LIST" > "$RESTORE_LIST.extra"
while IFS= read -r obsolete; do
    case "$obsolete" in "lib/modules/$KREL/"*) ;; *) exit 4 ;; esac
    case "$obsolete" in *../*|*'/..') exit 4 ;; esac
    rm -f -- "/$obsolete"
done < "$RESTORE_LIST.extra"
tar --xattrs --selinux --numeric-owner -C / -xzf "$BACKUP/host-modules.tar.gz"
rm -f "$RESTORE_LIST" "$RESTORE_LIST.extra"
cp "$BACKUP/vmlinuz.$SLOT" "$MNT/syslinux/vmlinuz.$SLOT.restore"
sync
mv -f "$MNT/syslinux/vmlinuz.$SLOT.restore" "$MNT/syslinux/vmlinuz.$SLOT"
IPID=$(pgrep -f '^/system/bin/init' | head -1)
if [ -n "$IPID" ]; then
    ARC_STAGE=/data/local/tmp/pc-root-restore-$(date -u +%Y%m%d-%H%M%S)-$$
    nsenter -t "$IPID" -m -p -U --root -- /system/bin/mkdir -p "$ARC_STAGE"
    gzip -dc "$BACKUP/android-adb.tar.gz" | nsenter -t "$IPID" -m -p -U --root -- /system/bin/tar -x -C "$ARC_STAGE"
    # Atomic replacement avoids ETXTBSY from running root daemons. Android
    # modules are retained; the full original /data/adb is also staged for recovery.
    nsenter -t "$IPID" -m -p -U --root -- /system/bin/sh -c '
        set -e
        original=$1/adb
        if [ -f "$original/ksud" ]; then
            cp -p "$original/ksud" /data/adb/ksud.restore
            mv -f /data/adb/ksud.restore /data/adb/ksud
            restorecon /data/adb/ksud
        else
            rm -f /data/adb/ksud
        fi
        if [ -f "$original/ksu/.allowlist" ]; then
            mkdir -p /data/adb/ksu
            cp -p "$original/ksu/.allowlist" /data/adb/ksu/.allowlist.restore
            mv -f /data/adb/ksu/.allowlist.restore /data/adb/ksu/.allowlist
            restorecon /data/adb/ksu/.allowlist
        else
            rm -f /data/adb/ksu/.allowlist
        fi
    ' sh "$ARC_STAGE"
    echo "Original Android /data/adb staged at $ARC_STAGE/adb; root modules were retained."
else
    echo 'ARC is stopped: restore android-adb.tar.gz inside ARC before using root modules.'
fi
if [ -f "$BACKUP/ksu-userspace.conf" ]; then cp -a "$BACKUP/ksu-userspace.conf" /etc/init/ksu-userspace.conf; else rm -f /etc/init/ksu-userspace.conf; fi
if [ -f "$BACKUP/arc-boot-continue.conf" ]; then cp -a "$BACKUP/arc-boot-continue.conf" /etc/init/arc-boot-continue.conf; fi
if [ -f "$BACKUP/arc-boot-continue-wait.sh" ]; then
    cp -a "$BACKUP/arc-boot-continue-wait.sh" /usr/local/sbin/arc-boot-continue-wait.sh
elif [ -f "$BACKUP/arc-wait.absent" ]; then
    rm -f /usr/local/sbin/arc-boot-continue-wait.sh
fi
initctl reload-configuration
depmod "$KREL"
sync
echo 'Original kernel and modules restored. Reboot to activate.'
