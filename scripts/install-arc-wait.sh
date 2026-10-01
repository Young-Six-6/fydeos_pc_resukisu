#!/usr/bin/env bash
set -Eeuo pipefail
test "$(id -u)" = 0
PKG=${PC_PACKAGE_DIR:-$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)}
CONF=/etc/init/arc-boot-continue.conf
WRAPPER=/usr/local/sbin/arc-boot-continue-wait.sh
if grep -qF 'exec /usr/local/sbin/arc-boot-continue-wait.sh' "$CONF"; then
    test -x "$WRAPPER"
    echo 'Existing ARC wait wrapper preserved.'
    exit 0
fi
mount -o remount,rw /
sh -n "$PKG/scripts/arc-boot-continue-wait.sh"
python3 - "$CONF" <<'PY'
import pathlib,re,sys
p=pathlib.Path(sys.argv[1]); text=p.read_text()
text,n=re.subn(r'^exec\s+/sbin/minijail0(?=\s)',
    'exec /usr/local/sbin/arc-boot-continue-wait.sh /sbin/minijail0',text,count=1,flags=re.M)
assert n==1,'Unrecognized ARC boot job; refusing to rewrite'
p.write_text(text)
PY
install -D -m 755 "$PKG/scripts/arc-boot-continue-wait.sh" "$WRAPPER"
initctl reload-configuration
