#!/usr/bin/env bash
set -Eeuo pipefail
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
test "$(id -u)" = 0
PKG=${PC_PACKAGE_DIR:-$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)}
VARIANT=${1:?Usage: deploy-pc.sh iris|apu [backup-directory]}
case "$VARIANT" in iris|apu) ;; *) exit 2 ;; esac
BOARD_NOW=$(sed -n 's/^CHROMEOS_RELEASE_BOARD=//p' /etc/lsb-release)
case "$VARIANT:$BOARD_NOW" in iris:amd64-fydeos_iris*|apu:amd64-fydeos_apu*) ;; *) echo 'Package and target board do not match'; exit 2 ;; esac
BACKUP=${2:-$(cat /mnt/stateful_partition/pc-resukisu-last-backup)}
case "$BACKUP" in /mnt/stateful_partition/pc-resukisu-backup-*) ;; *) exit 2 ;; esac
test -f "$BACKUP/COMPLETE"
REQUESTED=$VARIANT
source "$BACKUP/deployment.env"
case "$SLOT" in A|B) ;; *) exit 2 ;; esac
test -b "$ESP_DEV"
test "$VARIANT" = "$REQUESTED"
test "$BOARD" = "$BOARD_NOW"
test "$(uname -r)" = "$KREL"
D="$PKG/artifacts/$VARIANT"
(cd "$D" && sha256sum -c SHA256SUMS)
test "$(sha256sum "$PKG/bin/ksud-x86_64-resukisu-35203" | cut -d' ' -f1)" = 0911300cc0b7579538e3f3af16cc8323c1a6b8f99aea89c6dcfd0d18e84a7360
test "$(sha256sum "$PKG/bin/ReSukiSU_Manager.apk" | cut -d' ' -f1)" = e2398a21f1a372b00682d6504bd54f39926c392f833485c9f548f4df43d09699
(cd "$BACKUP" && sha256sum -c SHA256SUMS)
STAGE=$(mktemp -d /mnt/stateful_partition/pc-resukisu-stage.XXXXXX)
MNT=$(mktemp -d /tmp/pc-deploy-esp.XXXXXX)
CHANGED=0
cleanup() {
    rc=$?
    if mountpoint -q "$MNT"; then rm -f -- "$MNT/syslinux/vmlinuz.$SLOT.new"; fi
    umount "$MNT" 2>/dev/null || true
    rmdir "$MNT"
    if [ "$rc" != 0 ] && [ "$CHANGED" = 1 ]; then
        echo 'Deployment failed; restoring backup.'
        bash "$PKG/scripts/rollback-pc.sh" "$BACKUP" || echo "RESTORE FAILED: use $BACKUP manually. Do not reboot yet."
    fi
    rm -rf -- "$STAGE"
    echo "stage=$STAGE exit=$rc"
}
trap cleanup EXIT
# Reject traversal, links and entries outside this exact module release.
python3 - "$D/modules-$VARIANT.tar.gz" "$KREL" <<'PY'
import sys,tarfile
with tarfile.open(sys.argv[1]) as t:
    root='lib/modules/'+sys.argv[2]
    for m in t:
        assert m.name == root or m.name.startswith(root+'/'), m.name
        assert '..' not in m.name.split('/') and not m.name.startswith('/'),m.name
        assert m.isfile() or m.isdir(),m.name
PY
tar -C "$STAGE" -xzf "$D/modules-$VARIANT.tar.gz"
MDIR="$STAGE/lib/modules/$KREL"
find "$MDIR" -type f -name '*.ko' -printf '%P\n' | LC_ALL=C sort > "$STAGE/modules.list"
cmp "$STAGE/modules.list" "$D/modules.list"
find "/lib/modules/$KREL" -type f -name '*.ko' -printf '%P\n' | LC_ALL=C sort > "$STAGE/old-modules.list"
# The factory module set may differ from this port's module/built-in choices.
# Record obsolete .ko paths, then remove only those exact files after installation.
comm -23 "$STAGE/old-modules.list" "$D/modules.list" > "$STAGE/obsolete-modules.list"
find "$MDIR" -type f -name '*.ko' -print0 | xargs -0 modinfo -F vermagic | LC_ALL=C sort -u > "$STAGE/vermagic.txt"
cmp "$STAGE/vermagic.txt" "$D/vermagic.txt"
FREE_BYTES=$(df -B1 --output=avail / | tail -1 | tr -d ' ')
NEEDED=$(python3 - "$MDIR" "/lib/modules/$KREL" <<'PY'
import pathlib,sys
new,old=map(pathlib.Path,sys.argv[1:])
needed=16777216
for f in new.rglob('*'):
    if not f.is_file(): continue
    previous=old/f.relative_to(new)
    if previous.is_symlink(): raise SystemExit('Unexpected symlink: '+str(previous))
    size=previous.stat().st_size if previous.is_file() else 0
    needed+=max(f.stat().st_size-size,0)+4096
print(needed)
PY
)
[ "$FREE_BYTES" -gt "$NEEDED" ] || { echo 'Insufficient root space'; exit 3; }
mount -o rw "$ESP_DEV" "$MNT"
test "$(sha256sum "$MNT/syslinux/vmlinuz.$SLOT" | cut -d' ' -f1)" = "$OLD_KERNEL_SHA"
ESP_FREE=$(df -B1 --output=avail "$MNT" | tail -1 | tr -d ' ')
[ "$ESP_FREE" -gt "$(stat -c %s "$D/vmlinuz.A")" ] || { echo 'Insufficient ESP staging space'; exit 3; }
IPID=$(pgrep -f '^/system/bin/init' | head -1)
test -n "$IPID"
# Install the manager first. No new daemon lifecycle events run on the old kernel.
cat "$PKG/bin/ReSukiSU_Manager.apk" | nsenter -t "$IPID" -m -p -U --root -- /system/bin/sh -c '
    set -e
    /system/bin/cat > /data/local/tmp/ReSukiSU_Manager.apk
    chown 0:0 /data/local/tmp/ReSukiSU_Manager.apk
    chmod 644 /data/local/tmp/ReSukiSU_Manager.apk
    restorecon /data/local/tmp/ReSukiSU_Manager.apk
    pm install -r /data/local/tmp/ReSukiSU_Manager.apk
' 
mount -o remount,rw /
CHANGED=1
# Overwrite identical module paths: the small root filesystem cannot hold two full trees.
tar -C / -xzf "$D/modules-$VARIANT.tar.gz"
while IFS= read -r obsolete; do
    case "$obsolete" in /*|*../*|../*|*'/..') exit 4 ;; esac
    test -n "$obsolete"
    rm -f -- "/lib/modules/$KREL/$obsolete"
done < "$STAGE/obsolete-modules.list"
depmod "$KREL"
cp "$D/vmlinuz.A" "$MNT/syslinux/vmlinuz.$SLOT.new"
sync
mv -f "$MNT/syslinux/vmlinuz.$SLOT.new" "$MNT/syslinux/vmlinuz.$SLOT"
cat "$PKG/bin/ksud-x86_64-resukisu-35203" | nsenter -t "$IPID" -m -p -U --root -- /system/bin/sh -c '
    set -e
    /system/bin/cat > /data/local/tmp/ksud-pc-new
    mkdir -p /data/adb
    chown 0:0 /data/adb
    chmod 700 /data/adb
    cp /data/local/tmp/ksud-pc-new /data/adb/ksud.pc-new
    chown 0:0 /data/adb/ksud.pc-new
    chmod 755 /data/adb/ksud.pc-new
    mv -f /data/adb/ksud.pc-new /data/adb/ksud
    restorecon /data/adb/ksud
'
export PC_PACKAGE_DIR="$PKG"
bash "$PKG/scripts/install-arc-wait.sh"
bash "$PKG/scripts/install-startup-hook.sh"
test "$(sha256sum "$MNT/syslinux/vmlinuz.$SLOT" | cut -d' ' -f1)" = "$(sha256sum "$D/vmlinuz.A" | cut -d' ' -f1)"
find "/lib/modules/$KREL" -type f -name '*.ko' -printf '%P\n' | LC_ALL=C sort > "$STAGE/installed-modules.list"
cmp "$STAGE/installed-modules.list" "$D/modules.list"
sync
CHANGED=0
printf 'DEPLOYED variant=%s esp=%s slot=%s backup=%s\nReboot to activate.\n' "$VARIANT" "$ESP_DEV" "$SLOT" "$BACKUP"
