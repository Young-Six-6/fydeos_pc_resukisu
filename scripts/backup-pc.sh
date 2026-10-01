#!/usr/bin/env bash
set -Eeuo pipefail
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
test "$(id -u)" = 0
umask 077
KREL=6.12.54-01180-gb4e10020ba49-dirty
test "$(uname -r)" = "$KREL"
BOARD=$(sed -n 's/^CHROMEOS_RELEASE_BOARD=//p' /etc/lsb-release)
case "$BOARD" in amd64-fydeos_iris*) VARIANT=iris ;; amd64-fydeos_apu*) VARIANT=apu ;; *) echo "Unsupported PC board: $BOARD"; exit 2 ;; esac
BACKUP=${1:-/mnt/stateful_partition/pc-resukisu-backup-$(date -u +%Y%m%d-%H%M%S)}
case "$BACKUP" in /mnt/stateful_partition/pc-resukisu-backup-*) ;; *) echo 'Unexpected backup path'; exit 2 ;; esac
test ! -e "$BACKUP"
MNT=$(mktemp -d /tmp/pc-backup-esp.XXXXXX)
trap 'umount "$MNT" 2>/dev/null || true; rmdir "$MNT"' EXIT
ESP_DEV=''
parent=$(lsblk -no PKNAME "$(findmnt -n -o SOURCE /)" | head -1)
candidates=()
if [ -n "${PC_ESP:-}" ]; then candidates+=("$PC_ESP"); fi
if [ -n "$parent" ]; then
  case "$parent" in *[0-9]) candidates+=("/dev/${parent}p12") ;; *) candidates+=("/dev/${parent}12") ;; esac
fi
while IFS= read -r dev; do candidates+=("$dev"); done < <(blkid -t LABEL=EFI-SYSTEM -o device || true)
for dev in "${candidates[@]}"; do
  test -b "$dev" || continue
  if mount -o ro "$dev" "$MNT" 2>/dev/null; then
    if [ -s "$MNT/syslinux/vmlinuz.A" ] || [ -s "$MNT/syslinux/vmlinuz.B" ]; then ESP_DEV=$dev; break; fi
    umount "$MNT"
  fi
done
test -n "$ESP_DEV" || { echo 'FydeOS ESP was not found'; exit 3; }
SLOT=$(sed -n 's/.*BOOT_IMAGE=\/syslinux\/vmlinuz\.\([AB]\)\([[:space:]].*\|$\)/\1/p' /proc/cmdline)
case "$SLOT" in A|B) ;; *) echo 'Cannot identify active boot slot'; exit 4 ;; esac
test -s "$MNT/syslinux/vmlinuz.$SLOT"
mkdir -m 700 "$BACKUP"
cp -a "$MNT/syslinux/vmlinuz.$SLOT" "$BACKUP/vmlinuz.$SLOT"
tar -C "$MNT" -czf "$BACKUP/boot-config.tar.gz" --exclude='syslinux/vmlinuz.*' syslinux
OLD_KERNEL_SHA=$(sha256sum "$MNT/syslinux/vmlinuz.$SLOT" | cut -d' ' -f1)
test "$(sha256sum "$BACKUP/vmlinuz.$SLOT" | cut -d' ' -f1)" = "$OLD_KERNEL_SHA"
tar --xattrs --selinux --numeric-owner -C / -czf "$BACKUP/host-modules.tar.gz" "lib/modules/$KREL"
gzip -t "$BACKUP/host-modules.tar.gz"
IPID=$(pgrep -f '^/system/bin/init' | head -1)
test -n "$IPID"
if nsenter -t "$IPID" -m -p -U --root -- /system/bin/sh -c 'test -d /data/adb'; then
    nsenter -t "$IPID" -m -p -U --root -- /system/bin/tar -c -C /data adb | gzip > "$BACKUP/android-adb.tar.gz"
else
    touch "$BACKUP/android-adb.absent"
    tar -czf "$BACKUP/android-adb.tar.gz" --files-from /dev/null
fi
gzip -t "$BACKUP/android-adb.tar.gz"
if [ -f /etc/init/ksu-userspace.conf ]; then cp -a /etc/init/ksu-userspace.conf "$BACKUP/ksu-userspace.conf"; else touch "$BACKUP/ksu-userspace.absent"; fi
cp -a /etc/init/arc-boot-continue.conf "$BACKUP/arc-boot-continue.conf"
if [ -f /usr/local/sbin/arc-boot-continue-wait.sh ]; then cp -a /usr/local/sbin/arc-boot-continue-wait.sh "$BACKUP/arc-boot-continue-wait.sh"; else touch "$BACKUP/arc-wait.absent"; fi
printf 'VARIANT=%q\nBOARD=%q\nKREL=%q\nESP_DEV=%q\nSLOT=%q\nOLD_KERNEL_SHA=%q\n' "$VARIANT" "$BOARD" "$KREL" "$ESP_DEV" "$SLOT" "$OLD_KERNEL_SHA" > "$BACKUP/deployment.env"
(cd "$BACKUP" && sha256sum "vmlinuz.$SLOT" host-modules.tar.gz android-adb.tar.gz boot-config.tar.gz arc-boot-continue.conf > SHA256SUMS; if [ -f arc-boot-continue-wait.sh ]; then sha256sum arc-boot-continue-wait.sh >> SHA256SUMS; fi)
touch "$BACKUP/COMPLETE"
printf '%s\n' "$BACKUP" > /mnt/stateful_partition/pc-resukisu-last-backup
printf 'backup=%s\nesp=%s\nslot=%s\noriginal_kernel_sha256=%s\n' "$BACKUP" "$ESP_DEV" "$SLOT" "$OLD_KERNEL_SHA"
