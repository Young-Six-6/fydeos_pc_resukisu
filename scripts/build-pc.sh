#!/usr/bin/env bash
set -Eeuo pipefail
variant=${1:?Usage: build-pc.sh iris|apu}
case "$variant" in iris|apu) ;; *) exit 2 ;; esac
ROOT=${PC_BUILD_ROOT:-$HOME/pc-resukisu-susfs-20261005}
trap 'rc=$?; printf "%s\n" "$rc" > "$ROOT/$variant.build.exit"' EXIT
PKG=${PC_PACKAGE_DIR:-$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)}
K="$ROOT/kernel-$variant"
R="$ROOT/ReSukiSU-$variant"
OUT="$ROOT/dist-$variant"
MODOUT="$ROOT/modout-$variant"
JOBS=${JOBS:-6}
KREL=6.12.54-01180-gb4e10020ba49-dirty
test "$(git -C "$K" rev-parse HEAD)" = b4e10020ba49ded48a0e34144c5eb2fbc813cc2b
test "$(git -C "$R" rev-parse HEAD)" = 8770c7e324a22895703c4916b8a16520e0b81c79
test "$(git -C "$R" rev-list --count HEAD)" = 4503
test "$(readlink -f "$K/drivers/kernelsu")" = "$R/kernel"
grep -qx 'CONFIG_KSU_SUSFS=y' "$K/.config"
grep -qx 'CONFIG_KALLSYMS_ALL=y' "$K/.config"
if [ "$variant" = iris ]; then grep -qx 'CONFIG_DRM_I915=m' "$K/.config"; else grep -qx 'CONFIG_DRM_AMDGPU=m' "$K/.config"; fi
test ! -e "$OUT"
test ! -e "$MODOUT"
mkdir -p "$OUT" "$MODOUT"
export PATH=/opt/ddk/clang/clang-r536225/bin:$PATH
test "$(git hash-object /opt/ddk/clang/clang-r536225/bin/clang)" = aea05bce30ed310efe30e513da09759bc55df8c8
test "$(pahole --version)" = v1.25
export ARCH=x86_64 LLVM=1 LLVM_IAS=1 LOCALVERSION=-01180-gb4e10020ba49-dirty
export KBUILD_BUILD_USER=builder KBUILD_BUILD_HOST=pc-resukisu-buildhost
export KBUILD_BUILD_VERSION=33 KBUILD_BUILD_TIMESTAMP='Mon Oct 5 00:00:00 UTC 2026'
test "$(make -s -C "$K" kernelrelease)" = "$KREL"
LOG="$ROOT/logs/build-$variant.log"
make -j"$JOBS" -C "$K" bzImage modules > "$LOG" 2>&1
grep -qF -- '-- ReSukiSU version code: 35203' "$LOG"
make -j"$JOBS" -C "$K" INSTALL_MOD_STRIP=1 INSTALL_MOD_PATH="$MODOUT" modules_install >> "$LOG" 2>&1
MDIR="$MODOUT/lib/modules/$KREL"
rm -f "$MDIR/build" "$MDIR/source"
depmod -b "$MODOUT" "$KREL"
find "$MDIR" -type f -name '*.ko' -printf '%P\n' | LC_ALL=C sort > "$OUT/modules.list"
if [ -f "$PKG/configs/reference-$variant.modules" ]; then
  diff -u "$PKG/configs/reference-$variant.modules" "$OUT/modules.list" > "$OUT/module-set.diff" || { echo 'Module set changed; review module-set.diff'; exit 4; }
fi
find "$MDIR" -type f -name '*.ko' -print0 | xargs -0 modinfo -F vermagic | LC_ALL=C sort -u > "$OUT/vermagic.txt"
test "$(wc -l < "$OUT/vermagic.txt")" = 1
grep -q "^$KREL " "$OUT/vermagic.txt"
test -s "$MDIR/kernel/drivers/net/ethernet/intel/e1000/e1000.ko"
if [ "$variant" = iris ]; then
  test -s "$MDIR/kernel/drivers/gpu/drm/i915/i915.ko"
else
  test -s "$MDIR/kernel/drivers/gpu/drm/amd/amdgpu/amdgpu.ko"
  test -s "$MDIR/kernel/drivers/gpu/drm/radeon/radeon.ko"
fi
cp "$K/arch/x86/boot/bzImage" "$OUT/vmlinuz.A"
cp "$K/.config" "$OUT/build.config"
tar -C "$MODOUT" --sort=name --mtime='2026-10-05 00:00:00 UTC' --owner=0 --group=0 --numeric-owner -czf "$OUT/modules-$variant.tar.gz" "lib/modules/$KREL"
(cd "$OUT" && sha256sum vmlinuz.A "modules-$variant.tar.gz" build.config > SHA256SUMS)
grep -E ' (ksu_handle_execveat|ksu_handle_sys_reboot|susfs_get_version|susfs_set_uname)$' "$K/System.map" > "$OUT/features.txt"
python3 - "$variant" "$OUT" "$K" "$R" <<'PY'
import json, pathlib, subprocess, sys
variant, out, kernel, res = sys.argv[1:]
out = pathlib.Path(out)
data = dict(variant=variant, kernelrelease='6.12.54-01180-gb4e10020ba49-dirty', build=33,
            source=subprocess.check_output(['git','-C',kernel,'rev-parse','HEAD'],text=True).strip(),
            platform_tree=subprocess.check_output(['git','-C',kernel,'write-tree'],text=True).strip(),
            resukisu_commit=subprocess.check_output(['git','-C',res,'rev-parse','HEAD'],text=True).strip(),
            resukisu_version=35203, susfs='v2.3.0',
            modules=len((out/'modules.list').read_text().splitlines()),
            compiler=subprocess.check_output(['clang','--version'],text=True).splitlines()[0],
            pahole=subprocess.check_output(['pahole','--version'],text=True).strip(),
            vermagic=(out/'vermagic.txt').read_text().rstrip('\n'))
(out/'BUILD-INFO.json').write_text(json.dumps(data,indent=2)+'\n')
print(json.dumps(data,indent=2))
PY
printf '%s BUILD_AND_MODULES_OK\n' "$variant"
