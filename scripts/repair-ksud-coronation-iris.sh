#!/usr/bin/env bash
set -Eeuo pipefail
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

test "$(id -u)" = 0 || { echo 'Run this script as root on FydeOS.' >&2; exit 2; }
ARC_SOURCE=${1:-/data/local/tmp/ksud-pc-new}
EXPECTED_SHA256=0911300cc0b7579538e3f3af16cc8323c1a6b8f99aea89c6dcfd0d18e84a7360
EXPECTED_SIZE=5780680
IPID=$(pgrep -f '^/system/bin/init' | head -1)
test -n "$IPID" || { echo 'ARC init was not found.' >&2; exit 3; }
STAMP=$(date -u +%Y%m%dT%H%M%SZ)

echo "ARC init PID: $IPID"
echo "ARC source: $ARC_SOURCE"
echo "Expected SHA-256: $EXPECTED_SHA256"
nsenter -t "$IPID" -m -p -U --root -- /system/bin/sh -s "$ARC_SOURCE" "$EXPECTED_SHA256" "$EXPECTED_SIZE" "$STAMP" <<'ARC'
set -eu
SOURCE=$1
EXPECTED_SHA256=$2
EXPECTED_SIZE=$3
STAMP=$4
TARGET=/data/adb/ksud
BACKUP="/data/adb/ksud.pre-crown-repair-$STAMP"
TEMP="/data/adb/ksud.repair-$STAMP"

[ -f "$SOURCE" ] || { echo "Missing ARC source: $SOURCE" >&2; exit 4; }
SOURCE_SIZE=$(stat -c '%s' "$SOURCE")
SOURCE_SHA=$(sha256sum "$SOURCE" | awk '{print $1}')
[ "$SOURCE_SIZE" = "$EXPECTED_SIZE" ] || { echo "Unexpected source size: $SOURCE_SIZE" >&2; exit 5; }
[ "$SOURCE_SHA" = "$EXPECTED_SHA256" ] || { echo "Source SHA-256 mismatch: $SOURCE_SHA" >&2; exit 6; }

[ -f "$TARGET" ] || { echo "Expected existing daemon file: $TARGET" >&2; exit 7; }
TARGET_SIZE=$(stat -c '%s' "$TARGET")
TARGET_SHA=$(sha256sum "$TARGET" | awk '{print $1}')
[ "$TARGET_SIZE" = 0 ] && [ "$TARGET_SHA" = e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855 ] || {
    echo "Refusing to replace unexpected target: size=$TARGET_SIZE sha256=$TARGET_SHA" >&2; exit 8;
}
[ ! -e "$BACKUP" ] && [ ! -e "$TEMP" ] || { echo 'Repair backup/temp path already exists.' >&2; exit 9; }

cp -p "$TARGET" "$BACKUP"
{
    echo "target=$TARGET"
    echo "backup=$BACKUP"
    echo "previous_size=$TARGET_SIZE"
    echo "previous_sha256=$TARGET_SHA"
    echo "source=$SOURCE"
    echo "source_size=$SOURCE_SIZE"
    echo "source_sha256=$SOURCE_SHA"
    stat -c 'backup_mode=%a owner=%u:%g size=%s mtime=%y' "$BACKUP"
    ls -lZ "$BACKUP"
} > "$BACKUP.metadata"

cp "$SOURCE" "$TEMP"
chown 0:0 "$TEMP"
chmod 755 "$TEMP"
restorecon "$TEMP"
TEMP_SIZE=$(stat -c '%s' "$TEMP")
TEMP_SHA=$(sha256sum "$TEMP" | awk '{print $1}')
[ "$TEMP_SIZE" = "$EXPECTED_SIZE" ] && [ "$TEMP_SHA" = "$EXPECTED_SHA256" ] || {
    echo 'Staged daemon failed size/SHA-256 verification.' >&2; exit 10;
}
mv -f "$TEMP" "$TARGET"
restorecon "$TARGET"
sync

FINAL_SIZE=$(stat -c '%s' "$TARGET")
FINAL_SHA=$(sha256sum "$TARGET" | awk '{print $1}')
[ "$FINAL_SIZE" = "$EXPECTED_SIZE" ] && [ "$FINAL_SHA" = "$EXPECTED_SHA256" ] || {
    echo 'Installed daemon failed size/SHA-256 verification.' >&2; exit 11;
}
ls -lZ "$TARGET"
echo "installed_sha256=$FINAL_SHA"
echo "backup=$BACKUP"
"$TARGET" --version
ARC