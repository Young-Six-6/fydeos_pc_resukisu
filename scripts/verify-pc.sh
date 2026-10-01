#!/usr/bin/env bash
set -Eeuo pipefail
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
PKG=${1:-${PC_PACKAGE_DIR:-$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)}}
VARIANT=${2:-iris}
case "$VARIANT" in iris|apu) ;; *) exit 2 ;; esac
test "$(id -u)" = 0
uname -a
test "$(uname -r)" = 6.12.54-01180-gb4e10020ba49-dirty
grep -qF '#33 ' /proc/version
IPID=''
for attempt in $(seq 1 60); do
    IPID=$(pgrep -f '^/system/bin/init' | head -1 || true)
    if [ -n "$IPID" ] && [ "$(nsenter -t "$IPID" -m -p -U --root -- /system/bin/getprop sys.boot_completed 2>/dev/null)" = 1 ]; then break; fi
    sleep 5
done
test -n "$IPID"
test "$(nsenter -t "$IPID" -m -p -U --root -- /system/bin/getprop sys.boot_completed)" = 1
READY=0
for attempt in $(seq 1 30); do
    if python3 "$PKG/scripts/appid-check.py"; then READY=1; break; fi
    sleep 2
done
test "$READY" = 1
python3 "$PKG/scripts/susfs-check.py"
MANAGER_UID=$(nsenter -t "$IPID" -m -p -U --root -- /system/bin/cmd package list packages -U com.resukisu.resukisu | sed -n 's/^package:com\.resukisu\.resukisu .*uid:\([0-9]*\).*/\1/p')
LSP_UID=$(nsenter -t "$IPID" -m -p -U --root -- /system/bin/cmd package list packages -U org.lsposed.manager | sed -n 's/^package:org\.lsposed\.manager .*uid:\([0-9]*\).*/\1/p')
test -n "$MANAGER_UID"
python3 "$PKG/scripts/manager-context-check.py" --init-pid "$IPID" --manager-uid "$MANAGER_UID" "${LSP_UID:-$MANAGER_UID}"
find "/lib/modules/$(uname -r)" -type f -name '*.ko' -printf '%P\n' | LC_ALL=C sort > /tmp/pc-installed-modules.list
cmp /tmp/pc-installed-modules.list "$PKG/artifacts/$VARIANT/modules.list"
find "/lib/modules/$(uname -r)" -type f -name '*.ko' -print0 | xargs -0 modinfo -F vermagic | LC_ALL=C sort -u > /tmp/pc-installed-vermagic.txt
cmp /tmp/pc-installed-vermagic.txt "$PKG/artifacts/$VARIANT/vermagic.txt"
BOOT=$(cat /proc/sys/kernel/random/boot_id)
dmesg | grep -Ei 'KernelSU|SUSFS' | tail -70 || true
grep "$BOOT" /var/log/ksu-userspace.log || true
nsenter -t "$IPID" -m -p -U --root -- /system/bin/sh -c '
    /data/adb/ksud --version
    pm list packages -U | grep -E "resukisu|lsposed|kernelsu"
    for prop in /data/adb/modules/*/module.prop; do
        [ ! -f "$prop" ] || grep -E "^(id|version|versionCode)=" "$prop"
    done
    ps -A | grep -Ei "zygisk|lspd|lsposed" || true
    ls -l /data/adb/modules/zygisksu/disable /data/adb/modules/zygisk_lsposed/disable 2>/dev/null || true
'
lsmod | grep -E '^(i915|amdgpu|radeon|iwlwifi)' || true
ip -brief address
printf 'KERNEL_MANAGER_SUSFS_MODULES_OK variant=%s boot_id=%s\n' "$VARIANT" "$BOOT"
