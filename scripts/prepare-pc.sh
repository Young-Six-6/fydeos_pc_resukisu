#!/usr/bin/env bash
set -Eeuo pipefail
variant=${1:?Usage: prepare-pc.sh iris|apu}
case "$variant" in iris|apu) ;; *) exit 2 ;; esac
PKG=${PC_PACKAGE_DIR:-$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)}
ROOT=${PC_BUILD_ROOT:-$HOME/pc-resukisu-susfs-20261005}
K="$ROOT/kernel-$variant"
R="$ROOT/ReSukiSU-$variant"
test ! -e "$K"
test ! -e "$R"
mkdir -p "$ROOT/logs"
git init "$K"
git -C "$K" remote add origin https://chromium.googlesource.com/chromiumos/third_party/kernel
git -C "$K" fetch --depth=1 origin b4e10020ba49ded48a0e34144c5eb2fbc813cc2b
git -C "$K" checkout --detach FETCH_HEAD
git -C "$K" apply --index "$PKG/patches/chromeos-to-fydeos-$variant.patch"
test "$(git -C "$K" write-tree)" = "$(cat "$PKG/patches/$variant-platform-tree.txt")"
git clone https://github.com/ReSukiSU/ReSukiSU.git "$R"
git -C "$R" checkout --detach 8770c7e324a22895703c4916b8a16520e0b81c79
test "$(git -C "$R" rev-list --count HEAD)" = 4503
git -C "$R" apply "$PKG/patches/resukisu-arc-namespace.patch"
git -C "$K" apply "$PKG/patches/pc-$variant-resukisu-susfs.patch"
test "$(readlink -f "$K/drivers/kernelsu")" = "$R/kernel"
cp "$PKG/configs/official-$variant.config" "$K/.config"
git -C "$K" apply "$PKG/configs/official-to-$variant.patch"
export PATH=/opt/ddk/clang/clang-r536225/bin:$PATH ARCH=x86_64 LLVM=1 LLVM_IAS=1
export LOCALVERSION=-01180-gb4e10020ba49-dirty
test "$(pahole --version)" = v1.25
make -C "$K" olddefconfig
cmp "$K/.config" "$PKG/configs/final-$variant.config"
test "$(make -s -C "$K" kernelrelease)" = 6.12.54-01180-gb4e10020ba49-dirty
touch "$ROOT/$variant.prepared"
printf '%s PREPARED\n' "$variant"
