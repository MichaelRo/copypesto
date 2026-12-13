#!/bin/bash
# SPDX-License-Identifier: MIT
# Reports the size of a built macOS app and fails when it is over budget or when the networkless image decoder
# XPC service carries network symbols (docs/development.md).
#
#   scripts/check-macos-size.sh [path/to/Pesto.app] [budget-megabytes]
set -euo pipefail

APP="${1:-${MACOS_SIZE_DIR:-.build/size-mac}/Pesto.xcarchive/Products/Applications/Pesto.app}"
BUDGET_MB="${2:-${MACOS_SIZE_BUDGET_MB:-80}}"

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

decoder_bin="$APP/Contents/XPCServices/PestoImageDecoder.xpc/Contents/MacOS/PestoImageDecoder"
if [ ! -f "$decoder_bin" ]; then
    echo "error: PestoImageDecoder.xpc binary missing from $APP/Contents/XPCServices" >&2
    failed=1
else
    if ! decoder_symbols=$(nm "$decoder_bin" 2>&1); then
        echo "error: nm failed on PestoImageDecoder.xpc: $decoder_symbols" >&2
        failed=1
    elif grep -Eq 'URLMetadataFetcher|LinkPreviewLoader|RemoteGIFFetcher|BoundedDownload|NSURLSession|NSURLConnection|nw_connection_|URLSession' <<<"$decoder_symbols"; then
        echo "error: PestoImageDecoder.xpc carries network symbols" >&2
        failed=1
    fi
    if ! decoder_libs=$(otool -L "$decoder_bin" 2>&1); then
        echo "error: otool failed on PestoImageDecoder.xpc: $decoder_libs" >&2
        failed=1
    elif grep -Eq 'CFNetwork\.framework|Network\.framework' <<<"$decoder_libs"; then
        echo "error: PestoImageDecoder.xpc links a network framework" >&2
        failed=1
    fi
fi

limit=$((BUDGET_MB * 1048576))
if [ "$total" -gt "$limit" ]; then
    echo "error: the macOS app is $(mb "$total") MB, over the $BUDGET_MB MB budget" >&2
    failed=1
fi

[ "$failed" -eq 0 ] && echo "ok: macOS Pesto.app within $BUDGET_MB MB, PestoImageDecoder.xpc networkless"
exit "$failed"
