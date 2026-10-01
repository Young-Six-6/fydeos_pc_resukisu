#!/usr/bin/env bash
set -Eeuo pipefail
PIN=70a12c4fe88940ab2b0e6d763492dffa2f07e15a
TARGET=/opt/ddk/clang/clang-r536225
check_tools() {
  test "$(git hash-object "$TARGET/bin/clang")" = aea05bce30ed310efe30e513da09759bc55df8c8
  test "$(git hash-object "$TARGET/bin/clang-19")" = 769ca90c3e4c794b8c9aec96be8c8f3edfeee37f
  test "$(git hash-object "$TARGET/bin/lld")" = feef9d8a19e15f0c91d33c2481b9b091b74c389a
  "$TARGET/bin/clang" --version | grep -F '12833971'
  "$TARGET/bin/clang" --version | grep -F '19.0.1'
  "$TARGET/bin/ld.lld" --version | grep -F '19.0.1'
}
if [ -e "$TARGET" ]; then
  check_tools
  echo "Verified existing toolchain: $TARGET"
  exit 0
fi
WORK=${PC_TOOLCHAIN_WORK:-"$HOME/pc-clang-r536225-download"}
if [ -e "$WORK" ]; then
  echo "Download directory already exists: $WORK; choose another PC_TOOLCHAIN_WORK." >&2
  exit 2
fi
mkdir -p "$WORK/unpacked"
URL="https://android.googlesource.com/platform/prebuilts/clang/host/linux-x86/+archive/$PIN/clang-r536225.tar.gz"
curl --fail --location --retry 3 "$URL" -o "$WORK/clang-r536225.tar.gz"
tar -xzf "$WORK/clang-r536225.tar.gz" -C "$WORK/unpacked"
test -x "$WORK/unpacked/bin/clang"
test -x "$WORK/unpacked/bin/ld.lld"
test "$(git hash-object "$WORK/unpacked/bin/clang")" = aea05bce30ed310efe30e513da09759bc55df8c8
test "$(git hash-object "$WORK/unpacked/bin/clang-19")" = 769ca90c3e4c794b8c9aec96be8c8f3edfeee37f
test "$(git hash-object "$WORK/unpacked/bin/lld")" = feef9d8a19e15f0c91d33c2481b9b091b74c389a
sudo mkdir -p /opt/ddk/clang
sudo cp -a "$WORK/unpacked" "$TARGET"
check_tools
printf 'clang prebuilt commit=%s\narchive=%s\n' "$PIN" "$URL" > "$WORK/SOURCE.txt"
sha256sum "$WORK/clang-r536225.tar.gz" > "$WORK/SHA256SUMS"
echo "Installed toolchain: $TARGET"
