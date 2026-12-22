#!/bin/bash
# SPDX-License-Identifier: MIT
# Reports the size of a built macOS app and fails when it is over budget, when PestoCore.framework is duplicated or
# unlinked, when required helpers/extensions are missing, or when PestoCore.framework, PestoImageDecoder.xpc, or
# PestoControls.appex carry network code (docs/development.md).
#
#   scripts/check-macos-size.sh [path/to/Pesto.app] [budget-megabytes]
set -euo pipefail

APP="${1:-${MACOS_SIZE_DIR:-.build/size-mac}/Pesto.xcarchive/Products/Applications/Pesto.app}"
BUDGET_MB="${2:-${MACOS_SIZE_BUDGET_MB:-50}}"

[ -d "$APP" ] || { echo "error: no app at $APP (run make check-macos-size)" >&2; exit 2; }

bytes() { find "$1" -type f -exec stat -f%z {} + | awk '{s+=$1} END {printf "%d", s}'; }
mb() { awk -v b="$1" 'BEGIN {printf "%.1f", b / 1048576}'; }

total=$(bytes "$APP")
printf '%-34s %8s MB\n' "Pesto.app (macOS total)" "$(mb "$total")"
for sub in MacOS Frameworks XPCServices PlugIns; do
    if [ -d "$APP/Contents/$sub" ]; then
        printf '%-34s %8s MB\n' "  Contents/$sub" "$(mb "$(bytes "$APP/Contents/$sub")")"
    fi
done
if [ -f "$APP/Contents/Resources/Assets.car" ]; then
    car=$(stat -f%z "$APP/Contents/Resources/Assets.car")
    printf '%-34s %8s MB\n' "  Assets.car" "$(mb "$car")"
fi

failed=0

NETWORK_SYMBOLS='URLMetadataFetcher|LinkPreviewLoader|RemoteGIFFetcher|BoundedDownload|LPMetadataProvider|NSURLSession|NSURLConnection|nw_connection_|URLSession'
NETWORK_FRAMEWORKS='CFNetwork\.framework|Network\.framework|LinkPresentation\.framework'
NETWORK_IMPORT_LIBS='\(from (CFNetwork|Network|LinkPresentation|libnetwork)\)'
CORE_INSTALL_NAME='@rpath/PestoCore.framework/Versions/A/PestoCore'
ARCHIVE_ROOT="$(dirname "$(dirname "$(dirname "$APP")")")"
ARCHIVE_DSYM_DIR="$ARCHIVE_ROOT/dSYMs"
SIBLING_DSYM_DIR="$(dirname "$APP")"
REQUIRE_DSYMS=0
DSYM_DIR="$SIBLING_DSYM_DIR"
if [[ "$ARCHIVE_ROOT" == *.xcarchive ]] || [ -d "$ARCHIVE_DSYM_DIR" ]; then
    REQUIRE_DSYMS=1
    DSYM_DIR="$ARCHIVE_DSYM_DIR"
fi

dsym_dwarf_for() {
    local bundle_name="$1"
    local exec_name="$2"
    local candidate="$DSYM_DIR/${bundle_name}.dSYM/Contents/Resources/DWARF/${exec_name}"
    if [ -f "$candidate" ]; then
        printf '%s' "$candidate"
    fi
}

check_networkless() {
    local label="$1"
    local bin="$2"
    local dsym_bin="${3:-}"
    if [ ! -f "$bin" ]; then
        echo "error: $label binary missing at $bin" >&2
        failed=1
        return
    fi
    local syms
    if ! syms=$(nm -arch all "$bin" 2>&1); then
        echo "error: nm failed on $label: $syms" >&2
        failed=1
    elif grep -Eq "$NETWORK_SYMBOLS" <<<"$syms"; then
        echo "error: $label carries network symbols" >&2
        failed=1
    fi
    if [ "$REQUIRE_DSYMS" -eq 1 ] && [ -z "$dsym_bin" ]; then
        echo "error: missing companion dSYM for $label in $DSYM_DIR" >&2
        failed=1
    elif [ -n "$dsym_bin" ] && [ -f "$dsym_bin" ]; then
        local dsym_syms
        if ! dsym_syms=$(nm -arch all "$dsym_bin" 2>&1); then
            echo "error: nm failed on $label dSYM: $dsym_syms" >&2
            failed=1
        elif grep -Eq "$NETWORK_SYMBOLS" <<<"$dsym_syms"; then
            echo "error: $label dSYM carries network symbols" >&2
            failed=1
        fi
    fi
    local libs
    if ! libs=$(otool -arch all -L "$bin" 2>&1); then
        echo "error: otool -L failed on $label: $libs" >&2
        failed=1
    elif grep -Eq "$NETWORK_FRAMEWORKS" <<<"$libs"; then
        echo "error: $label links a network framework" >&2
        failed=1
    fi
    local imports
    if ! imports=$(dyld_info -imports "$bin" 2>&1); then
        echo "error: dyld_info -imports failed on $label: $imports" >&2
        failed=1
    elif grep -Eq "$NETWORK_SYMBOLS|$NETWORK_IMPORT_LIBS" <<<"$imports"; then
        echo "error: $label imports network symbols" >&2
        failed=1
    fi
}

check_shared_core_link() {
    local label="$1"
    local bin="$2"
    local expected_rpath="$3"
    local dsym_bin="${4:-}"
    if [ ! -f "$bin" ]; then
        echo "error: binary missing for $label at $bin" >&2
        failed=1
        return
    fi
    local libs
    if ! libs=$(otool -arch all -L "$bin" 2>&1); then
        echo "error: otool -L failed on $label: $libs" >&2
        failed=1
    elif ! grep -Fq "$CORE_INSTALL_NAME" <<<"$libs"; then
        echo "error: $label does not link $CORE_INSTALL_NAME" >&2
        failed=1
    fi
    local load_cmds
    if ! load_cmds=$(otool -arch all -l "$bin" 2>&1); then
        echo "error: otool -l failed on $label: $load_cmds" >&2
        failed=1
    elif ! grep -Fq "path $expected_rpath (" <<<"$load_cmds"; then
        echo "error: $label is missing expected LC_RPATH $expected_rpath" >&2
        failed=1
    fi
    local imports
    if ! imports=$(dyld_info -imports "$bin" 2>&1); then
        echo "error: dyld_info -imports failed on $label: $imports" >&2
        failed=1
    elif ! grep -Fq "(from PestoCore)" <<<"$imports"; then
        echo "error: $label imports no symbols from PestoCore.framework" >&2
        failed=1
    fi
    # Release archives strip executables (STRIP_INSTALLED_PRODUCT=YES), so inspect the unstripped companion dSYM
    # (mandatory inside an .xcarchive) across all architectures.
    local sym_target="$bin"
    if [ "$REQUIRE_DSYMS" -eq 1 ] && [ -z "$dsym_bin" ]; then
        echo "error: missing companion dSYM for $label in $DSYM_DIR" >&2
        failed=1
        return
    elif [ -n "$dsym_bin" ] && [ -f "$dsym_bin" ]; then
        sym_target="$dsym_bin"
    fi
    local defined
    if ! defined=$(nm -U -arch all "$sym_target" 2>&1); then
        echo "error: nm -U failed on $label ($sym_target): $defined" >&2
        failed=1
        return
    fi
    local n
    n=$(awk '$2 ~ /^[TDS]$/ && $3 ~ /^_\$s9PestoCore[0-9A-Za-z]/ {n++} END {print n + 0}' <<<"$defined")
    if [ "$n" -gt 0 ]; then
        echo "error: $label carries $n PestoCore symbols of its own; it must link PestoCore.framework" >&2
        failed=1
    fi
}

frameworks=$(find "$APP" -name 'PestoCore.framework' -type d | wc -l | tr -d ' ')
if [ "$frameworks" -ne 1 ]; then
    echo "error: expected PestoCore.framework once in the bundle, found $frameworks" >&2
    failed=1
elif [ ! -d "$APP/Contents/Frameworks/PestoCore.framework" ]; then
    echo "error: PestoCore.framework must sit in Contents/Frameworks, not inside a nested bundle" >&2
    failed=1
else
    fw_bin="$APP/Contents/Frameworks/PestoCore.framework/Versions/A/PestoCore"
    [ -f "$fw_bin" ] || fw_bin="$APP/Contents/Frameworks/PestoCore.framework/PestoCore"
    check_networkless "PestoCore.framework" "$fw_bin" "$(dsym_dwarf_for PestoCore.framework PestoCore)"
fi

for required_bundle in \
    "Contents/XPCServices/PestoMediaHelper.xpc" \
    "Contents/XPCServices/PestoImageDecoder.xpc" \
    "Contents/PlugIns/PestoControls.appex"; do
    if [ ! -d "$APP/$required_bundle" ]; then
        echo "error: required bundle missing: $required_bundle" >&2
        failed=1
    fi
done

check_shared_core_link "Pesto" "$APP/Contents/MacOS/Pesto" "@executable_path/../Frameworks" \
    "$(dsym_dwarf_for Pesto.app Pesto)"

for nested in "$APP"/Contents/XPCServices/*.xpc "$APP"/Contents/PlugIns/*.appex; do
    [ -d "$nested" ] || continue
    bundle_name=$(basename "$nested")
    exec_name=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$nested/Contents/Info.plist")
    check_shared_core_link "$bundle_name" "$nested/Contents/MacOS/$exec_name" \
        "@executable_path/../../../../Frameworks" "$(dsym_dwarf_for "$bundle_name" "$exec_name")"
done

check_networkless "PestoImageDecoder.xpc" \
    "$APP/Contents/XPCServices/PestoImageDecoder.xpc/Contents/MacOS/PestoImageDecoder" \
    "$(dsym_dwarf_for PestoImageDecoder.xpc PestoImageDecoder)"

check_networkless "PestoControls.appex" \
    "$APP/Contents/PlugIns/PestoControls.appex/Contents/MacOS/PestoControls" \
    "$(dsym_dwarf_for PestoControls.appex PestoControls)"

limit=$((BUDGET_MB * 1048576))
if [ "$total" -gt "$limit" ]; then
    echo "error: the macOS app is $(mb "$total") MB, over the $BUDGET_MB MB budget" >&2
    failed=1
fi

[ "$failed" -eq 0 ] && echo "ok: macOS Pesto.app within $BUDGET_MB MB, shared PestoCore.framework, networkless helpers"
exit "$failed"
