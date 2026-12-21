#!/system/bin/sh

SRC="$1"
OUT="$2"
CONTEXT="$3"
KEY_PRIMARY="SEC_FLOATING_FEATURE_GRAPHICS_SUPPORT_3D_SURFACE_TRANSITION_FLAG"

[ -n "$SRC" ] && [ -n "$OUT" ] && [ -n "$CONTEXT" ] || exit 1
[ -f "$SRC" ] && [ -s "$SRC" ] || exit 1
grep -q '</SecFloatingFeatureSet>' "$SRC" || exit 1

mkdir -p "${OUT%/*}" || exit 1
TMP="${OUT}.tmp.$$"

/data/adb/ksu/bin/busybox awk -v keys="SEC_FLOATING_FEATURE_GRAPHICS_SUPPORT_3D_SURFACE_TRANSITION_FLAG SEC_FLOATING_FEATURE_GRAPHICS_SUPPORT_CAPTURED_BLUR SEC_FLOATING_FEATURE_GRAPHICS_SUPPORT_PARTIAL_BLUR" '
BEGIN {
    count = split(keys, wanted, " ")
    for (i = 1; i <= count; i++) {
        seen[wanted[i]] = 0
    }
}
{
    line = $0
    for (i = 1; i <= count; i++) {
        key = wanted[i]
        if (index(line, "<" key ">") > 0) {
            sub("<" key ">.*</" key ">", "<" key ">TRUE</" key ">", line)
            seen[key] = 1
        }
    }
    if (index(line, "</SecFloatingFeatureSet>") > 0) {
        for (i = 1; i <= count; i++) {
            key = wanted[i]
            if (!seen[key]) {
                print "    <" key ">TRUE</" key ">"
                seen[key] = 1
            }
        }
    }
    print line
}
' "$SRC" > "$TMP" || { rm -f "$TMP"; exit 1; }

for key in \
    "$KEY_PRIMARY" \
    SEC_FLOATING_FEATURE_GRAPHICS_SUPPORT_CAPTURED_BLUR \
    SEC_FLOATING_FEATURE_GRAPHICS_SUPPORT_PARTIAL_BLUR
do
    grep -q "<$key>TRUE</$key>" "$TMP" || { rm -f "$TMP"; exit 1; }
done

chmod 0644 "$TMP" || { rm -f "$TMP"; exit 1; }
/system/bin/chcon "$CONTEXT" "$TMP" || { rm -f "$TMP"; exit 1; }
mv -f "$TMP" "$OUT" || { rm -f "$TMP"; exit 1; }
