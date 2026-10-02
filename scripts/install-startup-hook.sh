#!/usr/bin/env bash
set -Eeuo pipefail
test "$(id -u)" = 0
mount -o remount,rw /
cat > /etc/init/ksu-userspace.conf <<'JOB'
description "ReSukiSU ARC lifecycle fallback"
start on started arc-boot-continue
stop on stopping ui
task
script
    LOG=/var/log/ksu-userspace.log
    BOOT=$(cat /proc/sys/kernel/random/boot_id)
    echo "$(date -Is) boot_id=$BOOT waiting for ARC" >> "$LOG"
    for i in $(seq 1 60); do
        IPID=$(pgrep -f '^/system/bin/init' | head -1)
        if [ -n "$IPID" ]; then
            BC=$(nsenter -t "$IPID" -m -p -U --root -- /system/bin/getprop sys.boot_completed 2>/dev/null)
            if [ "$BC" = 1 ]; then
                POST_FS=0
                SERVICES=0
                BOOT_COMPLETED=0
                for attempt in $(seq 1 30); do
                    EVENTS=$(dmesg)
                    if printf '%s\n' "$EVENTS" | grep -Eq 'KernelSU: (on_post_fs_data!|post-fs-data triggered)'; then POST_FS=1; fi
                    if printf '%s\n' "$EVENTS" | grep -qF 'KernelSU: services triggered'; then SERVICES=1; fi
                    if printf '%s\n' "$EVENTS" | grep -qF 'KernelSU: on_boot_completed!'; then BOOT_COMPLETED=1; fi
                    if [ "$POST_FS" = 1 ] && [ "$SERVICES" = 1 ] && [ "$BOOT_COMPLETED" = 1 ]; then break; fi
                    sleep 1
                done
                if [ "$POST_FS" = 0 ]; then
                    echo "$(date -Is) boot_id=$BOOT fallback post-fs-data" >> "$LOG"
                    nsenter -t "$IPID" -m -p -U --root -- /data/adb/ksud post-fs-data >> "$LOG" 2>&1 || exit 1
                fi
                if [ "$SERVICES" = 0 ]; then
                    echo "$(date -Is) boot_id=$BOOT fallback services" >> "$LOG"
                    nsenter -t "$IPID" -m -p -U --root -- /data/adb/ksud services >> "$LOG" 2>&1 || exit 1
                fi
                if [ "$BOOT_COMPLETED" = 0 ]; then
                    echo "$(date -Is) boot_id=$BOOT fallback boot-completed" >> "$LOG"
                    nsenter -t "$IPID" -m -p -U --root -- /data/adb/ksud boot-completed >> "$LOG" 2>&1 || exit 1
                fi
                echo "$(date -Is) boot_id=$BOOT lifecycle ready" >> "$LOG"
                exit 0
            fi
        fi
        sleep 5
    done
    echo "$(date -Is) boot_id=$BOOT ARC timeout" >> "$LOG"
    exit 1
end script
JOB
chmod 644 /etc/init/ksu-userspace.conf
initctl reload-configuration
