#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
set -euo pipefail
source "$(dirname "$0")/lib-lock.sh"
take_locks heavy -- "$@"
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
for tool in xcodegen ffmpeg ffprobe python3; do command -v "$tool" >/dev/null; done
mkdir -p .build/motion
take="$(mktemp -d "$PWD/.build/motion/keyboard.XXXXXXXX")"
echo "$take"
device=""
runner=""
recording=""
cleanup() {
    if [[ -n "$recording" ]]; then kill -INT "$recording" 2>/dev/null || true; fi
    if [[ -n "$runner" ]]; then kill "$runner" 2>/dev/null || true; fi
    if [[ -n "$device" ]]; then
        xcrun simctl shutdown "$device" || true
        xcrun simctl delete "$device"
    fi
}
trap cleanup EXIT
runtime="$(scripts/pick-ios-simulator.sh --runtime)"
[ -n "$runtime" ] || { echo "keyboard-movie.sh: no available iOS Simulator runtime found." >&2; exit 1; }
case "${1:-iphone}" in
    iphone)
        type="$(scripts/pick-ios-simulator.sh --device-type '^iPhone [0-9]+ Pro Max$' --runtime-id "$runtime")"
        width=880
        ;;
    ipad)
        type="$(scripts/pick-ios-simulator.sh --device-type '^iPad Pro 13-inch' --runtime-id "$runtime")"
        width=1080
        ;;
    *) exit 2 ;;
esac
[ -n "$type" ] || { echo "keyboard-movie.sh: missing Simulator device type for $runtime." >&2; exit 1; }
make generate >"$take/generate.log"
name="Pesto Keyboard Preview $(uuidgen)"
device=$(xcrun simctl create "$name" "$type" "$runtime")
xcrun simctl boot "$device"
xcrun simctl bootstatus "$device" -b >"$take/boot.log"
xcrun simctl status_bar "$device" override --time 9:41 --batteryLevel 100 --batteryState charged
# The event draft has no invitees. Decline Calendar’s contact access before first launch.
xcrun simctl privacy "$device" revoke contacts com.apple.mobilecal

for appearance in light dark; do
    xcrun simctl ui "$device" appearance "$appearance"
    log="$take/$appearance.log"
    TEST_RUNNER_PESTO_MOVIE_SIM="$device" TEST_RUNNER_PESTO_MOVIE_NAME="$name" \
        xcodebuild -project Pesto.xcodeproj -scheme PestoMobile \
        -configuration Debug -derivedDataPath .build/xcode-ios-app -jobs 3 -destination "platform=iOS Simulator,id=$device" \
        -only-testing:PestoMobileUITests/KeyboardMovieUITests \
        -parallel-testing-enabled NO test >"$log" 2>&1 &
    runner=$!
    until grep -q 'Keyboard movie ready' "$log"; do
        if ! kill -0 "$runner" 2>/dev/null || ((SECONDS>600)); then tail -15 "$log"; exit 1; fi
        sleep 0.1
    done
    xcrun simctl io "$device" recordVideo --codec=h264 --mask=ignored "$take/$appearance.mov" >"$take/$appearance.video.log" 2>&1 &
    recording=$!
    sleep 6
    kill -INT "$recording"
    wait "$recording" || true
    recording=""
    wait "$runner"
    runner=""
    grep -q "KeyboardMovieUITests.* passed (" "$log"
    ffprobe -v error -select_streams v:0 -show_entries stream=duration -of csv=p=0 "$take/$appearance.mov" |
        awk '$1 >= 5 { ok=1 } END { exit !ok }'
    python3 scripts/keyboard_edit.py "$take/$appearance.mov" "$width"
    frames=$(ffprobe -v error -select_streams v:0 -show_entries stream=nb_frames -of csv=p=0 "$take/$appearance.mp4")
    [[ "$frames" == 300 ]] || { echo "Incomplete recording ($frames frames)" >&2; exit 1; }
    echo "$take/$appearance.mp4"
done
