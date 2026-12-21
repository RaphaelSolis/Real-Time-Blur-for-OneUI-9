#!/system/bin/sh

MODDIR=${0%/*}
BUSYBOX=/data/adb/ksu/bin/busybox
NSENTER=/system/bin/nsenter
FILES="$MODDIR/files"
SYSTEM_OUT="$FILES/floating_feature.system.xml"
VENDOR_OUT="$FILES/floating_feature.vendor.xml"
SYSTEM_TARGET=/system/etc/floating_feature.xml
VENDOR_TARGET=/vendor/etc/floating_feature.xml
LIB_SRC="$FILES/system/lib64/libandroid_runtime.so"
LIB_TARGET=/system/lib64/libandroid_runtime.so
LIB_SHA256=2208bfb04705c0e1d0aac7c7aa8d1fe758cff17563267098a27cbfb8d84f5fec
KEY="SEC_FLOATING_FEATURE_GRAPHICS_SUPPORT_3D_SURFACE_TRANSITION_FLAG"
LOG="$MODDIR/live_blur.log"

log_message() {
    echo "$(date '+%Y-%m-%d %H:%M:%S') $*" >> "$LOG" 2>/dev/null
}

pick_source() {
    relative_path="$1"
    fallback_file="$2"
    for module_dir in /data/adb/modules/aod-port /data/adb/modules/ProOneUI; do
        if [ -s "$module_dir/$relative_path" ] &&
           [ ! -e "$module_dir/disable" ] &&
           [ ! -e "$module_dir/remove" ] &&
           [ ! -e "$module_dir/skip_mount" ]; then
            printf '%s\n' "$module_dir/$relative_path"
            return 0
        fi
    done
    printf '%s\n' "$fallback_file"
}

prepare_file() {
    source_file="$1"
    output_file="$2"
    context="$3"
    sh "$MODDIR/floating_feature_merge.sh" "$source_file" "$output_file" "$context"
}

target_has_gate() {
    target_file="$1"
    "$NSENTER" -t 1 -m -- /system/bin/grep -q "<$KEY>TRUE</$KEY>" "$target_file" 2>/dev/null
}

mount_feature() {
    output_file="$1"
    target_file="$2"
    context="$3"
    if target_has_gate "$target_file"; then
        return 0
    fi
    /system/bin/chcon "$context" "$output_file" >/dev/null 2>&1 || return 1
    "$NSENTER" -t 1 -m -- "$BUSYBOX" mount -o bind "$output_file" "$target_file" >/dev/null 2>&1 || return 1
    target_has_gate "$target_file"
}

runtime_shim_mounted() {
    "$NSENTER" -t 1 -m -- "$BUSYBOX" grep -qF " $LIB_TARGET " /proc/self/mountinfo 2>/dev/null
}

runtime_shim_allowed() {
    attempts=$(cat "$MODDIR/.lib_boot_attempts" 2>/dev/null)
    case "$attempts" in
        ''|*[!0-9]*) attempts=0 ;;
    esac
    [ "$attempts" -lt 3 ]
}

mount_runtime_shim() {
    [ -s "$LIB_SRC" ] || return 1
    if runtime_shim_mounted; then
        return 0
    fi
    /system/bin/chown 0:0 "$LIB_SRC" >/dev/null 2>&1 || return 1
    /system/bin/chmod 0644 "$LIB_SRC" >/dev/null 2>&1 || return 1
    /system/bin/chcon u:object_r:system_lib_file:s0 "$LIB_SRC" >/dev/null 2>&1 || return 1
    actual_sha=$("$BUSYBOX" sha256sum "$LIB_SRC" 2>/dev/null | "$BUSYBOX" awk '{print $1}')
    [ "$actual_sha" = "$LIB_SHA256" ] || return 1
    "$NSENTER" -t 1 -m -- "$BUSYBOX" mount -o bind "$LIB_SRC" "$LIB_TARGET" >/dev/null 2>&1 || return 1
    runtime_shim_mounted
}

result=0

system_source=$(pick_source system/etc/floating_feature.xml "$SYSTEM_TARGET")
if prepare_file "$system_source" "$SYSTEM_OUT" u:object_r:system_file:s0; then
    if mount_feature "$SYSTEM_OUT" "$SYSTEM_TARGET" u:object_r:system_file:s0; then
        log_message "system floating_feature gate active"
    else
        log_message "system floating_feature mount failed"
        result=1
    fi
else
    log_message "system floating_feature prepare failed"
    result=1
fi

if [ -f "$VENDOR_TARGET" ]; then
    vendor_source=$(pick_source vendor/etc/floating_feature.xml "$VENDOR_TARGET")
    if prepare_file "$vendor_source" "$VENDOR_OUT" u:object_r:vendor_configs_file:s0; then
        if mount_feature "$VENDOR_OUT" "$VENDOR_TARGET" u:object_r:vendor_configs_file:s0; then
            log_message "vendor floating_feature gate active"
        else
            log_message "vendor floating_feature mount failed"
            result=1
        fi
    else
        log_message "vendor floating_feature prepare failed"
        result=1
    fi
fi

if ! runtime_shim_allowed; then
    log_message "libandroid_runtime blur shim skipped after repeated boot failures"
elif mount_runtime_shim; then
    log_message "libandroid_runtime blur shim active"
else
    log_message "libandroid_runtime blur shim mount failed"
    result=1
fi

exit "$result"
