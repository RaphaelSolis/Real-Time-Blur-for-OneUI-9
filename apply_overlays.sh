#!/system/bin/sh

MODDIR=${0%/*}
BUSYBOX=/data/adb/ksu/bin/busybox
CMD=/system/bin/cmd
OVERLAYS="$MODDIR/files/overlays"
STAGE=/data/local/tmp/live_glass_overlays
LOG="$MODDIR/live_blur.log"
OVERLAY_PREFIX="com.android.shell:"
TAB=$(printf '\t')
LIST="$STAGE/overlay_list.txt"

log_message() {
    echo "$(date '+%Y-%m-%d %H:%M:%S') $*" >> "$LOG" 2>/dev/null
}

[ -d "$OVERLAYS" ] || { log_message "overlay directory missing"; exit 1; }
[ -f "$OVERLAYS/overlay_manifest.tsv" ] || { log_message "overlay manifest missing"; exit 1; }

tries=0
while ! "$CMD" overlay list --user 0 >/dev/null 2>&1; do
    tries=$((tries + 1))
    [ "$tries" -ge 60 ] && { log_message "overlay service unavailable"; exit 1; }
    sleep 2
done

"$BUSYBOX" rm -rf "$STAGE" 2>/dev/null
"$BUSYBOX" mkdir -p "$STAGE" || exit 1
chown 0:0 "$STAGE" 2>/dev/null
chmod 0755 "$STAGE" 2>/dev/null
cp -f "$OVERLAYS"/*.xml "$STAGE"/ 2>/dev/null
chown 0:0 "$STAGE"/*.xml 2>/dev/null
chmod 0644 "$STAGE"/*.xml 2>/dev/null
/system/bin/chcon u:object_r:shell_data_file:s0 "$STAGE" 2>/dev/null
/system/bin/chcon u:object_r:shell_data_file:s0 "$STAGE"/*.xml 2>/dev/null

refresh_list() {
    "$CMD" overlay list --user 0 > "$LIST" 2>/dev/null
}

overlay_listed() {
    "$BUSYBOX" grep -qx "\[ \] $OVERLAY_PREFIX$1" "$LIST" 2>/dev/null ||
        "$BUSYBOX" grep -qx "\[x\] $OVERLAY_PREFIX$1" "$LIST" 2>/dev/null
}

overlay_active() {
    "$BUSYBOX" grep -qx "\[x\] $OVERLAY_PREFIX$1" "$LIST" 2>/dev/null
}

wait_listed() {
    name="$1"
    i=0
    while [ "$i" -lt 10 ]; do
        refresh_list
        if overlay_listed "$name"; then
            return 0
        fi
        sleep 0.2
        i=$((i + 1))
    done
    return 1
}

wait_active() {
    name="$1"
    i=0
    while [ "$i" -lt 10 ]; do
        refresh_list
        if overlay_active "$name"; then
            return 0
        fi
        sleep 0.2
        i=$((i + 1))
    done
    return 1
}

current_priority() {
    "$CMD" overlay dump --user 0 "$OVERLAY_PREFIX$1" 2>/dev/null |
        "$BUSYBOX" awk '/mPriority/ { print $NF; exit }'
}

ensure_priority() {
    name="$1"
    attempt=0
    while [ "$attempt" -lt 4 ]; do
        priority=$(current_priority "$name")
        [ "$priority" = "2147483647" ] && return 0
        output=$("$CMD" overlay set-priority --user 0 "$OVERLAY_PREFIX$name" highest 2>&1)
        [ -n "$output" ] && printf '%s\n' "$output" >> "$LOG" 2>/dev/null
        priority=$(current_priority "$name")
        [ "$priority" = "2147483647" ] && return 0
        attempt=$((attempt + 1))
        sleep 0.2
    done
    log_message "priority warning for $name (priority=$priority)"
    return 1
}

fabricate_xml_overlay() {
    name="$1"
    target="$2"
    xml="$3"
    attempt=0
    while [ "$attempt" -lt 4 ]; do
        refresh_list
        if overlay_listed "$name"; then
            return 0
        fi
        output=$("$CMD" overlay fabricate --target "$target" --name "$name" --file "$STAGE/$xml" 2>&1)
        rc=$?
        [ -n "$output" ] && printf '%s\n' "$output" >> "$LOG" 2>/dev/null
        if wait_listed "$name"; then
            return 0
        fi
        attempt=$((attempt + 1))
        sleep 1
    done
    log_message "fabricate failed for $name (rc=$rc)"
    return 1
}

enable_overlay() {
    name="$1"
    attempt=0
    while [ "$attempt" -lt 4 ]; do
        output=$("$CMD" overlay enable --user 0 "$OVERLAY_PREFIX$name" 2>&1)
        rc=$?
        [ -n "$output" ] && printf '%s\n' "$output" >> "$LOG" 2>/dev/null
        if wait_active "$name"; then
            return 0
        fi
        attempt=$((attempt + 1))
        sleep 0.2
    done
    log_message "enable failed for $name (rc=$rc)"
    return 1
}

ensure_xml_overlay() {
    name="$1"
    target="$2"
    xml="$3"
    [ -s "$STAGE/$xml" ] || { log_message "missing staged xml: $xml"; return 1; }
    refresh_list
    if ! overlay_listed "$name"; then
        fabricate_xml_overlay "$name" "$target" "$xml" || return 1
    fi
    if ! overlay_active "$name"; then
        enable_overlay "$name" || return 1
    fi
    ensure_priority "$name" >/dev/null 2>&1
    return 0
}

ensure_bool_overlay() {
    name="$1"
    target="$2"
    res="$3"
    typ="$4"
    val="$5"
    refresh_list
    if ! overlay_listed "$name"; then
        attempt=0
        while [ "$attempt" -lt 4 ]; do
            output=$("$CMD" overlay fabricate --target "$target" --name "$name" "$target:$res" "$typ" "$val" 2>&1)
            rc=$?
            [ -n "$output" ] && printf '%s\n' "$output" >> "$LOG" 2>/dev/null
            if wait_listed "$name"; then
                break
            fi
            attempt=$((attempt + 1))
            sleep 1
        done
        overlay_listed "$name" || { log_message "bool fabricate failed for $name (rc=$rc)"; return 1; }
    fi
    if ! overlay_active "$name"; then
        enable_overlay "$name" || return 1
    fi
    ensure_priority "$name" >/dev/null 2>&1
    return 0
}

pass=1
remaining=1
while [ "$pass" -le 4 ]; do
    remaining=0

    while IFS="$TAB" read -r name target xml; do
        [ -n "$name" ] || continue
        case "$name" in \#*) continue ;; esac
        ensure_xml_overlay "$name" "$target" "$xml" || remaining=$((remaining + 1))
    done < "$OVERLAYS/overlay_manifest.tsv"

    if [ -f "$OVERLAYS/bool_manifest.tsv" ]; then
        while IFS="$TAB" read -r name target res typ val; do
            [ -n "$name" ] || continue
            case "$name" in \#*) continue ;; esac
            ensure_bool_overlay "$name" "$target" "$res" "$typ" "$val" || remaining=$((remaining + 1))
        done < "$OVERLAYS/bool_manifest.tsv"
    fi

    [ "$remaining" -eq 0 ] && break
    log_message "overlay pass $pass incomplete: $remaining overlay(s) remaining"
    sleep 1
    pass=$((pass + 1))
done

refresh_list
total=0
active=0
while IFS="$TAB" read -r name target xml; do
    [ -n "$name" ] || continue
    case "$name" in \#*) continue ;; esac
    total=$((total + 1))
    if overlay_active "$name"; then
        active=$((active + 1))
    else
        log_message "overlay not active: $name"
    fi
done < "$OVERLAYS/overlay_manifest.tsv"

if [ -f "$OVERLAYS/bool_manifest.tsv" ]; then
    while IFS="$TAB" read -r name target res typ val; do
        [ -n "$name" ] || continue
        case "$name" in \#*) continue ;; esac
        total=$((total + 1))
        if overlay_active "$name"; then
            active=$((active + 1))
        else
            log_message "overlay not active: $name"
        fi
    done < "$OVERLAYS/bool_manifest.tsv"
fi

"$BUSYBOX" rm -rf "$STAGE" 2>/dev/null
log_message "glass overlays verified: $active/$total active"
[ "$active" -eq "$total" ]
