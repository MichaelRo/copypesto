#!/bin/bash
# SPDX-License-Identifier: MIT
# Reports the size of a built iOS app and fails when it is over budget or when PestoCore is compiled into an
# extension instead of being the one embedded framework (docs/development.md, "iOS app size").
#
#   scripts/check-ios-size.sh [path/to/Pesto.app] [budget-megabytes]
#
# `make check-mobile-size` archives one first (Release, generic iOS device, unsigned, so binaries are stripped as in
# a real archive) and runs this on it. The budget is on the sum of the file sizes in the bundle, before App Thinning
# and compression, so it is a ceiling on growth, not the number the App Store shows (the iPhone download drops the
# iPad half of the icons).
set -euo pipefail

APP="${1:-${MOBILE_SIZE_DIR:-.build/size}/Pesto.xcarchive/Products/Applications/Pesto.app}"
BUDGET_MB="${2:-${IOS_SIZE_BUDGET_MB:-32}}"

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

executable_of() { /usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$1/Info.plist"; }

# A Swift module's symbols start with $s<length><name>: 9PestoCore. Defined (not undefined) ones mean a copy.
core_copies() {
    nm -U "$1" 2>/dev/null | awk '$2 !~ /^[Uu]$/ && $0 ~ /\$s9PestoCore[A-Z0-9a-z]/ {n++} END {print n + 0}'
}

copies=0
for appex in "$APP"/PlugIns/*.appex; do
    [ -d "$appex" ] || continue
    n=$(core_copies "$appex/$(executable_of "$appex")")
    if [ "$n" -gt 0 ]; then
        echo "error: $(basename "$appex") carries $n PestoCore symbols of its own; it must link the shared framework" >&2
        copies=$((copies + 1))
    fi
done
[ "$copies" -eq 0 ] || failed=1

frameworks=$(find "$APP" -name 'PestoCore.framework' -type d | wc -l | tr -d ' ')
if [ "$frameworks" -ne 1 ]; then
    echo "error: expected PestoCore.framework once in the bundle, found $frameworks" >&2
    failed=1
elif [ ! -d "$APP/Frameworks/PestoCore.framework" ]; then
    echo "error: PestoCore.framework must sit in the app's Frameworks folder, not inside an extension" >&2
    failed=1
fi

# App Store Connect asks every bundle whose binary calls a required-reason API for its own privacy manifest.
for bundle in "$APP" "$APP"/PlugIns/*.appex "$APP"/Frameworks/*.framework; do
    [ -d "$bundle" ] || continue
    if [ ! -f "$bundle/PrivacyInfo.xcprivacy" ]; then
        echo "error: $(basename "$bundle") has no PrivacyInfo.xcprivacy" >&2
        failed=1
    fi
done

# The symbols are read whole before grep: `nm | grep -q` under pipefail ends with nm's SIGPIPE (141) on an early
# match, which made the guard never fire.
framework_binary="$APP/Frameworks/PestoCore.framework/PestoCore"
framework_symbols=""
[ -f "$framework_binary" ] && framework_symbols=$(nm "$framework_binary" 2>/dev/null || true)
if grep -Eq 'URLMetadataFetcher|LinkPreviewLoader|RemoteGIFFetcher|BoundedDownload|NSURLSession' <<<"$framework_symbols"; then
    echo "error: PestoCore.framework carries network symbols; link previews belong in PestoCoreNetworking (app only)" >&2
    failed=1
fi

limit=$((BUDGET_MB * 1048576))
if [ "$total" -gt "$limit" ]; then
    echo "error: the app is $(mb "$total") MB, over the $BUDGET_MB MB budget" >&2
    failed=1
fi

[ "$failed" -eq 0 ] && echo "ok: one PestoCore framework, no extension copies, within $BUDGET_MB MB"
exit "$failed"
