#!/system/bin/sh

MODDIR=${0%/*}
BUSYBOX=/data/adb/ksu/bin/busybox
SETTINGS=/system/bin/settings
LOG="$MODDIR/live_blur.log"

[ -f "$MODDIR/disable" ] && exit 0
[ -f "$MODDIR/remove" ] && exit 0

exec 9>"$MODDIR/.service.lock"
"$BUSYBOX" flock -n 9 || exit 0

log_message() {
    echo "$(date '+%Y-%m-%d %H:%M:%S') $*" >> "$LOG" 2>/dev/null
}

ensure_setting() {
    namespace="$1"
    key="$2"
    wanted="$3"
    current=$("$SETTINGS" get "$namespace" "$key" 2>/dev/null)
    if [ "$current" != "$wanted" ]; then
        "$SETTINGS" put "$namespace" "$key" "$wanted" 2>/dev/null
    fi
}

ensure_settings() {
    ensure_setting global disable_window_blurs 0
    ensure_setting global accessibility_reduce_transparency 0
    ensure_setting system accessibility_reduce_transparency 0
    ensure_setting system minimal_battery_use 0
    ensure_setting system ultra_powersaving_mode 0
    ensure_setting system sem_power_mode_ebs_option 0
    ensure_setting system powersaving_switch 0
    ensure_setting system psm_switch 0

    theme_pkg=$("$SETTINGS" get system current_sec_active_themepackage 2>/dev/null)
    if [ -n "$theme_pkg" ] && [ "$theme_pkg" != "null" ]; then
        "$SETTINGS" delete system current_sec_active_themepackage 2>/dev/null
        log_message "cleared blocking theme package: $theme_pkg"
    fi
}

sh "$MODDIR/apply_glass_mounts.sh" >/dev/null 2>&1

until [ "$(getprop sys.boot_completed)" = "1" ]; do
    sleep 2
done
sleep 2

attempts=$(cat "$MODDIR/.lib_boot_attempts" 2>/dev/null)
case "$attempts" in
    ''|*[!0-9]*) attempts=0 ;;
esac
if [ "$attempts" -gt 0 ] && [ "$attempts" -lt 3 ]; then
    rm -f "$MODDIR/.lib_boot_attempts" 2>/dev/null
fi

ensure_settings
sh "$MODDIR/apply_overlays.sh"

boot_id=$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)
if [ -n "$boot_id" ]; then
    echo "$boot_id" > "$MODDIR/.overlay_ready_boot"
fi

while true; do
    [ -f "$MODDIR/disable" ] && exit 0
    [ -f "$MODDIR/remove" ] && exit 0
    ensure_settings
    sleep 60
done
