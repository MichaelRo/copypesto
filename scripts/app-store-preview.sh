#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
set -euo pipefail
source "$(dirname "$0")/lib-lock.sh"
take_locks heavy -- "$@"
cd "$(dirname "$0")/.."

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
output="$PWD/.build/motion"
derived="$PWD/.build/xcode-ios-app"
runtime="$(scripts/pick-ios-simulator.sh --runtime)"
[ -n "$runtime" ] || { echo "app-store-preview.sh: no available iOS Simulator runtime found." >&2; exit 1; }
architecture="$(uname -m)"
sdk_version="$(xcrun --sdk iphonesimulator --show-sdk-version)"
copy="Meet at Gate B7 at noon"
# PESTO_PREVIEW_DATE=2026-11-04 shows that day in the iPad's status bar, for a film whose Mac shows the same day.
status_time='9:41'
if [[ -n "${PESTO_PREVIEW_DATE:-}" ]]; then
    status_time="$(date -j -f '%Y-%m-%d %H:%M:%S' "$PESTO_PREVIEW_DATE 09:41:00" '+%Y-%m-%dT%H:%M:%S.000%z' | sed -E 's/([0-9]{2})$/:\1/')" \
        || { echo "app-store-preview.sh: PESTO_PREVIEW_DATE must look like 2026-11-04" >&2; exit 2; }
fi
devices=()
recording_pid=""
test_pid=""
mkdir -p "$output"

cleanup() {
    if [[ -n "$recording_pid" ]]; then
        kill -INT "$recording_pid" 2>/dev/null || true
        wait "$recording_pid" || true
    fi
    if [[ -n "$test_pid" ]]; then
        kill -TERM "$test_pid" 2>/dev/null || true
        wait "$test_pid" || true
    fi
    for device in "${devices[@]+${devices[@]}}"; do
        xcrun simctl shutdown "$device" >/dev/null 2>&1 || true
        xcrun simctl delete "$device" || true
    done
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

usage() {
    echo "Usage: $0 [iphone|ipad|all] [--trip | --store-both | --store-dark | --web [light|dark|both]]" >&2
    exit 2
}

case "${1:-all}" in
    all) layouts=(iphone ipad) ;;
    iphone|ipad) layouts=("$1") ;;
    *) usage ;;
esac
mode=store
appearances=(light)
if [[ $# -eq 2 && "$2" == --trip ]]; then
    mode=trip
elif [[ $# -eq 2 && "$2" == --store-both ]]; then
    appearances=(light dark)
elif [[ $# -eq 2 && "$2" == --store-dark ]]; then
    appearances=(dark)
elif [[ $# -gt 1 ]]; then
    [[ "$2" == --web && $# -le 3 ]] || usage
    mode=web
    case "${3:-both}" in
        both) appearances=(light dark) ;;
        light|dark) appearances=("$3") ;;
        *) usage ;;
    esac
fi

tools=(xcodegen ffmpeg ffprobe python3 rg)
if [[ "$mode" == web ]]; then tools+=(cwebp); fi
for tool in "${tools[@]}"; do
    command -v "$tool" >/dev/null || { echo "Install $tool before capturing previews." >&2; exit 1; }
done

phone="$(scripts/pick-ios-simulator.sh --device-type '^iPhone [0-9]+ Pro Max$' --runtime-id "$runtime")"
[ -n "$phone" ] || phone="$(scripts/pick-ios-simulator.sh --device-type '^iPhone [0-9]+ Pro$' --runtime-id "$runtime")"
pad="$(scripts/pick-ios-simulator.sh --device-type '^iPad Pro 13-inch' --runtime-id "$runtime")"
[ -n "$pad" ] || pad="$(scripts/pick-ios-simulator.sh --device-type '^iPad Pro' --runtime-id "$runtime")"
for layout in "${layouts[@]}"; do
    type="$phone"
    if [[ "$layout" == ipad ]]; then type="$pad"; fi
    if [[ -z "$type" ]]; then
        echo "Xcode is missing a compatible $layout simulator device type for $runtime." >&2
        exit 1
    fi
done

take_name=app-store-take
if [[ "$mode" == web ]]; then take_name=web-take; fi
take="$(mktemp -d "$output/$take_name.XXXXXXXX")"
echo "Keeping this recording and its logs in $take"

git rev-parse HEAD > "$take/SOURCE"
make generate
xcodebuild -project Pesto.xcodeproj -scheme PestoMobile -configuration Debug \
    -destination 'generic/platform=iOS Simulator' -derivedDataPath "$derived" ARCHS="$architecture" \
    -only-testing:PestoMobileUITests/AppStorePreviewTests build-for-testing \
    > "$take/build.log" 2>&1 || { tail -80 "$take/build.log"; exit 1; }
test_run="$derived/Build/Products/PestoMobile_iphonesimulator$sdk_version-$architecture.xctestrun"
[[ -f "$test_run" ]] || { echo "No test runner found at $test_run" >&2; exit 1; }

wait_for_test_marker() {
    local marker="$1" log="$2" deadline=$((SECONDS + 300))
    while [[ ! -e "$log" ]] || ! rg -q "$marker" "$log"; do
        (( SECONDS < deadline )) && kill -0 "$test_pid" 2>/dev/null || { tail -100 "$log"; return 1; }
        sleep 0.1
    done
}

capture() {
    local layout="$1" appearance="$2" type test device prefix web=0
    prefix="$take/$layout"
    if [[ "$mode" == store && "$appearance" == dark ]]; then prefix="$prefix-dark"; fi
    if [[ "$mode" == web ]]; then
        web=1
        prefix="$prefix-$appearance"
    fi
    if [[ "$layout" == iphone ]]; then
        type=$phone
        test="test_whenPreviewRuns_thenPasteAndPictureSearchWork"
    else
        type=$pad
        test="test_whenPreviewRunsOnIPad_thenTripAndPictureSearchWork"
    fi

    if [[ "$mode" == trip ]]; then test="test_whenOrganizingATrip_thenCopyFlightAndGateTogether"; fi

    device=$(xcrun simctl create "Pesto Preview $layout $appearance" "$type" "$runtime")
    devices+=("$device")
    xcrun simctl boot "$device"
    xcrun simctl bootstatus "$device" -b
    # A new simulator takes the host's region, so its status bar could say "4 Nov" beside an en_US app.
    xcrun simctl spawn "$device" defaults write -g AppleLocale en_US
    xcrun simctl shutdown "$device"
    xcrun simctl boot "$device"
    xcrun simctl bootstatus "$device" -b
    xcrun simctl ui "$device" appearance "$appearance"
    xcrun simctl status_bar "$device" override --dataNetwork wifi --wifiMode active --wifiBars 3 \
        --cellularMode active --cellularBars 4 --batteryState discharging --batteryLevel 100
    # A call of its own, last: with any other argument the simulator (iOS 27.2) shows the wrong weekday for a date.
    xcrun simctl status_bar "$device" override --time "$status_time"

    if [[ "$layout" == iphone && "$mode" != trip ]]; then
        # UIKit's system Paste control reads this disposable simulator's clipboard. The app's test seam separately
        # signals the presence of the same fictional copy, without touching a host clipboard or live app store.
        printf '%s' "$copy" | xcrun simctl pbcopy "$device"
    fi

    echo "Capturing $layout in $appearance on $device"
    TEST_RUNNER_PESTO_STORE_PREVIEW=1 TEST_RUNNER_PESTO_STORE_PREVIEW_COPY="$copy" \
        TEST_RUNNER_PESTO_PREVIEW_APPEARANCE="$appearance" TEST_RUNNER_PESTO_WEB_PREVIEW="$web" xcodebuild \
        -xctestrun "$test_run" -destination "platform=iOS Simulator,id=$device" \
        -resultBundlePath "$prefix.xcresult" -parallel-testing-enabled NO -only-testing:"PestoMobileUITests/AppStorePreviewTests/$test" \
        test-without-building > "$prefix.test.log" 2>&1 &
    test_pid=$!
    wait_for_test_marker '^PESTO_FOOTAGE_START$' "$prefix.test.log"

    xcrun simctl io "$device" recordVideo --codec=h264 --mask=ignored --force "$prefix.raw.mov" \
        > "$prefix.record.log" 2>&1 &
    recording_pid=$!
    wait_for_test_marker '^PESTO_FOOTAGE_END$' "$prefix.test.log"
    kill -INT "$recording_pid"
    wait "$recording_pid" || true
    recording_pid=""
    if ! wait "$test_pid"; then
        tail -100 "$prefix.test.log"
        return 1
    fi
    test_pid=""
    rg -q 'Recording started' "$prefix.record.log" || { cat "$prefix.record.log"; return 1; }

    xcrun simctl shutdown "$device"
}

for layout in "${layouts[@]}"; do
    for appearance in "${appearances[@]}"; do
        capture "$layout" "$appearance"
    done
done

for layout in "${layouts[@]}"; do
    for appearance in "${appearances[@]}"; do
        if [[ "$mode" == web ]]; then
            python3 scripts/preview_edit.py "$take/$layout-$appearance.raw.mov" "$output/web-$layout-$appearance.mp4" "$layout" --web
        else
            name="$layout"
            if [[ "$appearance" == dark ]]; then name="$name-dark"; fi
            destination="$output/app-store-$name.mp4"
            if [[ "$mode" == trip ]]; then
                python3 scripts/preview_edit.py "$take/$name.raw.mov" "$output/app-store-trip-$name.mp4" "$layout" --trip
            else
                python3 scripts/preview_edit.py "$take/$name.raw.mov" "$destination" "$layout"
            fi
        fi
    done
done
