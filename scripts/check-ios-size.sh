#!/bin/bash
# SPDX-License-Identifier: MIT
# Reports the size of a built iOS app and fails when it is over budget, when PestoCore is compiled into an extension
# instead of being the one embedded framework, when any bundle lacks a privacy manifest, or when PestoCore.framework
# or any extension carries network symbols or links a network framework (docs/development.md, "iOS app size").
#
#   scripts/check-ios-size.sh [path/to/Pesto.app] [budget-megabytes]
#
# `make check-mobile-size` archives one first (Release, generic iOS device, unsigned, so binaries are stripped as in
# a real archive) and runs this on it. The budget is on the sum of the file sizes in the bundle, before App Thinning
# and compression, so it is a ceiling on growth, not the number the App Store shows (the iPhone download drops the
# iPad half of the icons).
set -euo pipefail

APP="${1:-${MOBILE_SIZE_DIR:-.build/size}/Pesto.xcarchive/Products/Applications/Pesto.app}"
BUDGET_MB="${2:-${IOS_SIZE_BUDGET_MB:-30}}"

[ -d "$APP" ] || { echo "error: no app at $APP (run make check-mobile-size)" >&2; exit 2; }

bytes() { find "$1" -type f -exec stat -f%z {} + | awk '{s+=$1} END {printf "%d", s}'; }
mb() { awk -v b="$1" 'BEGIN {printf "%.1f", b / 1048576}'; }

total=$(bytes "$APP")
printf '%-34s %8s MB\n' "Pesto.app (total)" "$(mb "$total")"
if [ -d "$APP/Frameworks" ]; then
    printf '%-34s %8s MB\n' "  Frameworks" "$(mb "$(bytes "$APP/Frameworks")")"
fi
for appex in "$APP"/PlugIns/*.appex; do
    [ -d "$appex" ] || continue
    printf '%-34s %8s MB\n' "  $(basename "$appex")" "$(mb "$(bytes "$appex")")"
done
car=$(find "$APP" -maxdepth 1 -name Assets.car -exec stat -f%z {} + 2>/dev/null || echo 0)
printf '%-34s %8s MB\n' "  Assets.car (app)" "$(mb "${car:-0}")"

failed=0

NETWORK_SYMBOLS='URLMetadataFetcher|LinkPreviewLoader|RemoteGIFFetcher|BoundedDownload|LPMetadataProvider|NSURLSession|NSURLConnection|nw_connection_|URLSession'
NETWORK_FRAMEWORKS='CFNetwork\.framework|Network\.framework|LinkPresentation\.framework'
NETWORK_IMPORT_LIBS='\(from (CFNetwork|Network|LinkPresentation|libnetwork)\)'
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

executable_of() { /usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$1/Info.plist"; }

# Inspects both the shipped binary (which may strip non-global symbols in Release) and its unstripped companion dSYM
# (mandatory inside an .xcarchive), plus linked frameworks and dyld imports.
check_networkless() {
    local label="$1"
    local bin="$2"
    local dsym_bin="${3:-}"
    if [ ! -f "$bin" ]; then
        echo "error: $label binary missing at $bin" >&2
        failed=1
        return
    fi
    # Symbols are read whole before grep: `nm | grep -q` under pipefail ends with nm's SIGPIPE (141) on an early match.
    local syms
    if ! syms=$(nm "$bin" 2>&1); then
        echo "error: nm failed on $label: $syms" >&2
        failed=1
    elif grep -Eq "$NETWORK_SYMBOLS" <<<"$syms"; then
        echo "error: $label carries network symbols; link previews belong in PestoCoreNetworking (app only)" >&2
        failed=1
    fi
    if [ "$REQUIRE_DSYMS" -eq 1 ] && [ -z "$dsym_bin" ]; then
        echo "error: missing companion dSYM for $label in $DSYM_DIR" >&2
        failed=1
    elif [ -n "$dsym_bin" ] && [ -f "$dsym_bin" ]; then
        local dsym_syms
        if ! dsym_syms=$(nm "$dsym_bin" 2>&1); then
            echo "error: nm failed on $label dSYM: $dsym_syms" >&2
            failed=1
        elif grep -Eq "$NETWORK_SYMBOLS" <<<"$dsym_syms"; then
            echo "error: $label dSYM carries network symbols; link previews belong in PestoCoreNetworking (app only)" >&2
            failed=1
        fi
    fi
    local libs
    if ! libs=$(otool -L "$bin" 2>&1); then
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

# A Swift module's symbols start with $s<length><name>: 9PestoCore, 18PestoExtensionCore, or 13PestoMobileUI.
# Global defined (T/D/S) ones mean a static copy (local t/d/s symbols in a dSYM are Swift's per-module
# value-witness and outlined copy helpers).
core_copies() {
    local target="$1"
    local dsym_bin="${2:-}"
    if [ -n "$dsym_bin" ] && [ -f "$dsym_bin" ]; then
        target="$dsym_bin"
    fi
    nm -U "$target" 2>/dev/null | awk '$2 ~ /^[TDS]$/ && $3 ~ /^_\$s(9PestoCore|18PestoExtensionCore|13PestoMobileUI)[0-9A-Za-z]/ {n++} END {print n + 0}'
}

HEAVY_EXTENSION_FRAMEWORKS='PestoCore\.framework|SwiftData\.framework|CoreData\.framework|Vision\.framework|NaturalLanguage\.framework|LocalAuthentication\.framework|CoreSpotlight\.framework|PDFKit\.framework'

check_extension_lean() {
    local label="$1"
    local bin="$2"
    local libs
    if ! libs=$(otool -L "$bin" 2>&1); then
        echo "error: otool -L failed on $label: $libs" >&2
        failed=1
        return
    fi
    if grep -Eq "$HEAVY_EXTENSION_FRAMEWORKS" <<<"$libs"; then
        echo "error: $label links PestoCore or a heavy framework; extensions must link PestoExtensionCore alone" >&2
        failed=1
    fi
    if [ "$label" != "PestoShare.appex" ] && grep -Eq 'AVFoundation\.framework' <<<"$libs"; then
        echo "error: $label links AVFoundation.framework (only PestoShare may)" >&2
        failed=1
    fi
}

copies=0
for appex in "$APP"/PlugIns/*.appex; do
    [ -d "$appex" ] || continue
    bundle_name=$(basename "$appex")
    exec_name=$(executable_of "$appex")
    dsym_bin=$(dsym_dwarf_for "$bundle_name" "$exec_name")
    n=$(core_copies "$appex/$exec_name" "$dsym_bin")
    if [ "$n" -gt 0 ]; then
        echo "error: $bundle_name carries $n PestoCore/PestoExtensionCore symbols of its own; it must link the shared framework" >&2
        copies=$((copies + 1))
    fi
    check_networkless "$bundle_name" "$appex/$exec_name" "$dsym_bin"
    check_extension_lean "$bundle_name" "$appex/$exec_name"
done
[ "$copies" -eq 0 ] || failed=1

for fw_name in PestoCore PestoExtensionCore PestoMobileUI; do
    frameworks=$(find "$APP" -name "${fw_name}.framework" -type d | wc -l | tr -d ' ')
    if [ "$frameworks" -ne 1 ]; then
        echo "error: expected ${fw_name}.framework once in the bundle, found $frameworks" >&2
        failed=1
    elif [ ! -d "$APP/Frameworks/${fw_name}.framework" ]; then
        echo "error: ${fw_name}.framework must sit in the app's Frameworks folder, not inside an extension" >&2
        failed=1
    fi
done

# App Store Connect asks every bundle whose binary calls a required-reason API for its own privacy manifest.
for bundle in "$APP" "$APP"/PlugIns/*.appex "$APP"/Frameworks/*.framework; do
    [ -d "$bundle" ] || continue
    if [ ! -f "$bundle/PrivacyInfo.xcprivacy" ]; then
        echo "error: $(basename "$bundle") has no PrivacyInfo.xcprivacy" >&2
        failed=1
    fi
done

check_networkless "PestoCore.framework" "$APP/Frameworks/PestoCore.framework/PestoCore" \
    "$(dsym_dwarf_for PestoCore.framework PestoCore)"
check_networkless "PestoExtensionCore.framework" "$APP/Frameworks/PestoExtensionCore.framework/PestoExtensionCore" \
    "$(dsym_dwarf_for PestoExtensionCore.framework PestoExtensionCore)"
check_extension_lean "PestoExtensionCore.framework" "$APP/Frameworks/PestoExtensionCore.framework/PestoExtensionCore"
check_networkless "PestoMobileUI.framework" "$APP/Frameworks/PestoMobileUI.framework/PestoMobileUI" \
    "$(dsym_dwarf_for PestoMobileUI.framework PestoMobileUI)"
check_extension_lean "PestoMobileUI.framework" "$APP/Frameworks/PestoMobileUI.framework/PestoMobileUI"

limit=$((BUDGET_MB * 1048576))
if [ "$total" -gt "$limit" ]; then
    echo "error: the app is $(mb "$total") MB, over the $BUDGET_MB MB budget" >&2
    failed=1
fi

[ "$failed" -eq 0 ] && echo "ok: shared PestoCore & lean PestoExtensionCore frameworks, no extension copies, networkless, within $BUDGET_MB MB"
exit "$failed"
