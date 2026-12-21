#!/system/bin/sh

MODDIR=${0%/*}

[ -f "$MODDIR/disable" ] && exit 0
[ -f "$MODDIR/remove" ] && exit 0

if [ -x /data/adb/ksu/bin/resetprop ]; then
    /data/adb/ksu/bin/resetprop -n ro.surface_flinger.supports_background_blur 1
fi

SAFE="$MODDIR/.lib_boot_attempts"
attempts=$(cat "$SAFE" 2>/dev/null)
case "$attempts" in
    ''|*[!0-9]*) attempts=0 ;;
esac
if [ "$attempts" -lt 3 ]; then
    attempts=$((attempts + 1))
    echo "$attempts" > "$SAFE" 2>/dev/null
fi

sh "$MODDIR/apply_glass_mounts.sh"
