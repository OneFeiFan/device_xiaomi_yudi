#!/system/bin/sh
# Run on a stopped guest. Preserve a separate original selection for each kit.
set -eu
umask 077
reviewed=
failed=710b9aac16e6eaa88a93775f1b760ecde04a64bfab18d4614c76cfe77dbafc6f
persist() {
    # REC ships Toybox fsync. Never use a system-wide sync fallback.
    if [ "$rec" = 1 ] || command -v fsync >/dev/null 2>&1; then
        fsync "$1" || {
            echo "YUDI_SELECTION_UNCONFIRMED check-active-and-history" >&2
            exit 1
        }
    fi
}
known_failed() {
    case "$1" in
        710b9aac16e6eaa88a93775f1b760ecde04a64bfab18d4614c76cfe77dbafc6f) return 0 ;;
        ca5ff38eec72bd141098fad871e4d7a058aaab27af6eb9192dc5e3d7599e5587) return 0 ;;
        ecafab151ef281b94cb984d3274a6fdd55d68ed01f2db20f5eb00387aa99065c) return 0 ;;
        51197fc408d73af2b37c697a8659d15b0ad241a31d8b1f1dd82cc551aa57c331) return 0 ;;
    esac
    return 1
}
permit_target() {
    if known_failed "$1"; then
        echo "YUDI_SELECTION_REFUSED known-failed-launcher" >&2
        exit 1
    fi
}
case "$#:$1" in
    2:select|2:restore) mode=$1 ;;
    4:restore-past-failed)
        mode=rescue
        test "$2" = b547db4849179a974e1cc46b176a16ea4eef61d9e19491cf801e260e0f58a611
        test "$3" = "$failed"
        test "$4" = 1b570cd7e1852319133b60e639b8b272e988671f7821412a50148b41bad6889f
        reviewed=$4 ;;
    3:restore-reviewed)
        mode=restore
        reviewed=$3
        case "$reviewed" in *[!0-9a-f]*) exit 2;; esac
        test "${#reviewed}" = 64
        test "$(printf '%.16s' "$reviewed")" != "$(printf '%.16s' "$2")" ;;
    *) exit 2 ;;
esac
sha=$2
case "$sha" in *[!0-9a-f]*) exit 2;; esac
test "${#sha}" = 64
test ! -d /sys/module/xnu
r=/data/adb/yudi-macos
check=/data/adb/modules/yudi.macos.launcher/launch.sh
rec=0
if command -v getprop >/dev/null && [ "$(getprop init.svc.recovery)" = running ]; then
    test "$(getprop ro.product.device)" = yudi
    test "$(getprop twrp.user.0.decrypt)" = 1
    check=/system/bin/yudi-launch.sh
    rec=1
fi
if [ -n "$reviewed" ]; then test "$rec" = 1; fi
test -f "$check" && test ! -L "$check" || exit 1
test "$(id -u)" = 0
test "$(readlink -f "$r")" = "$r"
test "$(stat -c '%u:%g:%a' "$r")" = 0:0:700
test ! -L "$r/.select.lock"
if [ -e "$r/.select.lock" ]; then
    test -f "$r/.select.lock"
    test "$(stat -c %h "$r/.select.lock")" = 1
fi
exec 9>>"$r/.select.lock"
flock -n 0 <&9
test ! -e "$r/.fox-next" && test ! -L "$r/.fox-next" || { echo "Resolve pending Android boot first" >&2; exit 1; }
test ! -e "$r/.upgrade-pending" && test ! -L "$r/.upgrade-pending" || { echo "Resolve pending upgrade first" >&2; exit 1; }
# Recheck after taking the same lock used by yudi-recovery.sh.
test ! -d /sys/module/xnu
if [ "$rec" = 1 ]; then
    for node in /tmp/yudi-recovery-live /sys/module/yudi_dma16 /sys/module/yudi_scanout; do
        test ! -e "$node" && test ! -L "$node" || exit 1
    done
fi
rev=kit-$(printf '%.16s' "$sha")
slot="$r/selection-$rev"
active="$r/active.conf"
test ! -L "$active"
release="$r/releases/$rev"
tmp=$(mktemp -d "$r/.selection-XXXXXXXX")
cleanup() {
    rm -f "$tmp/new" "$tmp/current" "$tmp/saved" "$tmp/rejected" "$tmp/removed" "$tmp/bound"
    for sub in restored failed fallback; do
        if [ -d "$tmp/$sub" ] && [ ! -L "$tmp/$sub" ]; then
            rm -f "$tmp/$sub/before.conf" "$tmp/$sub/no-default"
            rmdir "$tmp/$sub" || :
        fi
    done
    rmdir "$tmp" || :
}
trap cleanup EXIT
check_recovery() {
    report=$(sh "$1/start.sh" --check recovery)
    printf '%s\n' "$report" | grep -qx 'YUDI_RECOVERY_READY=1'
    printf '%s\n' "$report" | grep -qx 'YUDI_RELEASE_VERIFIED'
}
# A REC selection does not change disk contents. Changing guest applications or
# switching work disks requires the corresponding installer transaction.
check_previous() {
    conf=$1
    test -f "$conf" && test ! -L "$conf" || exit 1
    old=$(sed -n 's/^launcher_sha256=//p' "$conf")
    case "$old" in *[!0-9a-f]*) exit 1;; esac
    test "${#old}" = 64
    if [ -n "$reviewed" ]; then test "$old" = "$reviewed"; fi
    previous=kit-$(printf '%.16s' "$old")
    printf 'revision=%s\nlauncher_sha256=%s\n' "$previous" "$old" >"$tmp/bound"
    cmp -s "$tmp/bound" "$conf"
    prior="$r/releases/$previous"
    test "$(readlink -f "$prior")" = "$prior"
    test "$(stat -c '%u:%g:%a' "$prior")" = 0:0:700
    test -f "$prior/start.sh" && test ! -L "$prior/start.sh" || exit 1
    test "$(sha256sum "$prior/start.sh" | cut -d ' ' -f1)" = "$old"
    if [ "$mode" = restore ]; then
        permit_target "$old"
        # Validate the destination on this ramdisk before publication.
        check_recovery "$prior"
    elif ! known_failed "$old"; then
        # The previous kit may need its own older ramdisk when restored.
        sh "$prior/start.sh" --check
    fi
    for item in WORK-DISK GRAPHICS MACOS-BUILD guest/yudi-payload.img firmware/trustcache.bin; do
        cmp -s "$release/$item" "$prior/$item" || {
            echo "YUDI_REC_SELECTION_CONFLICT $item" >&2
            exit 1
        }
    done
}
printf 'revision=%s\nlauncher_sha256=%s\n' "$rev" "$sha" >"$tmp/new"
if [ -e "$active" ]; then
    test -f "$active"
    cp -p "$active" "$tmp/current"
fi
case "$mode" in
rescue)
    # Explicit maintenance under the original selection lock. Only the exact
    # two recorded edges are accepted. No failed-kit launcher is invoked.
    bridge=kit-$(printf '%.16s' "$failed")
    mid="$r/releases/$bridge"
    saved="$r/selection-$bridge"
    for d in "$slot" "$mid" "$saved" "$release"; do
        test -d "$d" && test "$(readlink -f "$d")" = "$d" || exit 1
        test "$(stat -c '%u:%g:%a' "$d")" = 0:0:700
    done
    for d in "$slot" "$saved"; do
        test ! -e "$d/no-default" && test ! -L "$d/no-default" || exit 1
    done
    for conf in "$active" "$slot/before.conf" "$saved/before.conf"; do
        test -f "$conf" && test ! -L "$conf" || exit 1
        test "$(stat -c '%u:%g:%a:%h' "$conf")" = 0:0:600:1
    done
    cmp -s "$active" "$tmp/new"
    cmp -s "$tmp/current" "$tmp/new"
    printf 'revision=%s\nlauncher_sha256=%s\n' "$bridge" "$failed" >"$tmp/saved"
    cmp -s "$slot/before.conf" "$tmp/saved"
    test -f "$mid/start.sh" && test ! -L "$mid/start.sh" || exit 1
    digest_matches() {
        sum=$(sha256sum "$1") || exit 1
        test "${sum%% *}" = "$2" || exit 1
    }
    digest_matches "$mid/start.sh" "$failed"
    # The original 1b57 launcher predates the FIT1 Boot guard. Check the
    # running kernel AND installed pair, never relying on the slot alone.
    test "$(getprop ro.boot.slot_suffix)" = _a
    test -b /dev/block/by-name/boot_a
    test -b /dev/block/by-name/recovery_a
    digest_matches /sys/kernel/notes 2e195ee42079413a5dada2fe1bd7cddb577ccaf93c81e77338e8724adcac9579
    digest_matches /system/bin/yudi-recovery.sh 3f9e14d51463d1f8aa13e9221022ac278249fc5540ba29f310c512ed71548719
    digest_matches /dev/block/by-name/boot_a 4a478ef84f4476c960286fc8cb92e9cf389a0a089db598db9dc287cad3a1f0fa
    digest_matches /dev/block/by-name/recovery_a 917d5ad61f904a21f902dcd685fcbb43ed2d81d9385a4bd9cca997d8570d9b83
    sh "$check" --check "$r"
    sh "$release/start.sh" --check
    (mode=restore; check_previous "$saved/before.conf")
    cmp -s "$active" "$tmp/new"
    cmp -s "$slot/before.conf" "$tmp/saved"
    cmp -s "$saved/before.conf" "$tmp/bound"
    # tmp/bound is generated from the fully checked destination identity.
    # Preserve both original records. Never publish the intermediate digest.
    persist "$tmp/bound"
    mv "$tmp/bound" "$active"
    ;;
select)
    permit_target "$sha"
    test "$(readlink -f "$release")" = "$release"
    test "$(stat -c '%u:%g:%a' "$release")" = 0:0:700
    test -f "$release/start.sh" && test ! -L "$release/start.sh" || exit 1
    test "$(sha256sum "$release/start.sh" | cut -d ' ' -f1)" = "$sha"
    if [ "$rec" = 1 ] || [ -f "$release/REC-INPUT.sha256" ]; then
        # Staging can happen anywhere. Selecting this release needs a matching
        # live ramdisk, a stopped guest and the original work disk.
        check_recovery "$release"
    else
        sh "$release/start.sh" --check
    fi
    if test -f "$active"; then
        sh "$check" --check "$r"
        if cmp -s "$active" "$tmp/new"; then echo YUDI_ALREADY_SELECTED; exit 0; fi
        if [ "$rec" = 1 ]; then check_previous "$active"; fi
    fi
    # Publish the entire fallback before switching. After an interruption
    # only reuse the exact fallback for the still-active version.
    if [ -e "$slot" ] || [ -L "$slot" ]; then
        test "$(readlink -f "$slot")" = "$slot"
        test "$(stat -c '%u:%g:%a' "$slot")" = 0:0:700
        if [ -f "$active" ]; then
            test ! -e "$slot/no-default" && test ! -L "$slot/no-default" || exit 1
            test -f "$slot/before.conf" && test ! -L "$slot/before.conf" || exit 1
            cmp -s "$active" "$slot/before.conf"
        else
            test -f "$slot/no-default" && test ! -L "$slot/no-default" || exit 1
            test ! -e "$slot/before.conf" && test ! -L "$slot/before.conf" || exit 1
        fi
    else
        mkdir -m 700 "$tmp/fallback"
        if test -f "$active"; then cp -p "$active" "$tmp/fallback/before.conf"; else touch "$tmp/fallback/no-default"; fi
        mv "$tmp/fallback" "$slot"
    fi
    if [ -f "$active" ]; then
        persist "$slot/before.conf"
    else
        persist "$slot/no-default"
    fi
    persist "$slot"
    persist "$r"
    persist "$tmp/new"
    mv "$tmp/new" "$active"
    ;;
restore)
    test "$(readlink -f "$slot")" = "$slot"
    test "$(stat -c '%u:%g:%a' "$slot")" = 0:0:700
    test ! -L "$slot/no-default" && test ! -L "$slot/before.conf" || exit 1
    if [ -n "$reviewed" ]; then
        # A swipe authorizes only the exact pair shown, never unselection or
        # transaction cleanup. Revalidate both under the launch lock.
        test ! -e "$slot/no-default"
        for file in "$active" "$slot/before.conf"; do
            test -f "$file" && test ! -L "$file" || exit 1
            test "$(stat -c '%u:%g:%a:%h' "$file")" = 0:0:600:1
        done
        cmp -s "$active" "$tmp/new"
        sh "$check" --check "$r"
        if ! known_failed "$sha"; then sh "$release/start.sh" --check; fi
    fi
    # An interrupted restore can have published the old selection already.
    # Retire its record only when the exact saved state is present.
    if ! cmp -s "$active" "$tmp/new"; then
        if [ -f "$slot/before.conf" ] && [ ! -e "$slot/no-default" ] && cmp -s "$active" "$slot/before.conf"; then
            sh "$check" --check "$r"
            if [ "$rec" = 1 ]; then check_previous "$slot/before.conf"; fi
        elif [ ! -e "$active" ] && [ -f "$slot/no-default" ] && [ ! -e "$slot/before.conf" ]; then
            :
        else
            exit 1
        fi
        persist "$r"
        mv "$slot" "$tmp/restored"
        echo "YUDI_SELECTION_OK restore $rev"
        exit 0
    fi
    if test -f "$slot/no-default"; then
        test ! -e "$slot/before.conf"
        mv "$active" "$tmp/removed"
        persist "$r"
        mv "$slot" "$tmp/restored"
        echo YUDI_INITIAL_STATE_RESTORED
        exit 0
    fi
    test -f "$slot/before.conf"
    if [ "$rec" = 1 ]; then check_previous "$slot/before.conf"; fi
    cp -p "$slot/before.conf" "$tmp/saved"
    if [ "$rec" = 1 ]; then cmp -s "$tmp/bound" "$tmp/saved"; fi
    target=$(sed -n 's/^launcher_sha256=//p' "$tmp/saved")
    permit_target "$target"
    persist "$tmp/saved"
    mv "$tmp/saved" "$active"
    ;;
*) exit 2;;
esac
persist "$r"
if ! sh "$check" --check "$r"; then
    if test -f "$tmp/current"; then mv "$tmp/current" "$active"; else mv "$active" "$tmp/rejected"; fi
    persist "$r"
    if test "$mode" = select; then mv "$slot" "$tmp/failed"; fi
    exit 1
fi
if test "$mode" = restore; then mv "$slot" "$tmp/restored"; fi
echo "YUDI_SELECTION_OK $mode $rev"
