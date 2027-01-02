#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Records the scenes of the App Store previews on a Simulator of its own:
# scripts/store-film.sh <iphone|ipad> <folder> [test...]
# Each scene becomes <scene>.mov, and <scene>.txt says when the recording started and when and where each touch landed.
set -euo pipefail
source "$(dirname "$0")/lib-lock.sh"
take_locks heavy -- "$@"
cd "$(dirname "$0")/.."
kind="${1:?iphone or ipad}"
output="${2:?a folder for the recordings}"
shift 2
mkdir -p "$output" .build
output="$(cd "$output" && pwd)"
source scripts/store-simulator.sh
make generate >"$work/generate.log"
swift scripts/export-marketing-app-icons.swift "$work/source-icons" >"$work/icons.log" 2>&1 || true
only=()
for name in "${@:-}"; do only+=("-only-testing:PestoMobileUITests/StoreFilmTests${name:+/$name}"); done
touch "$work/test.log"
python3 scripts/film_camera.py "$work/test.log" "$output" store-film "$device" &
helper=$!
if [[ "$kind" == iphone ]]; then
    # The system's Paste button reads this Simulator's own clipboard.
    copied="$(sed -nE 's/.*static let copied = "(.*)"/\1/p' Tests/PestoMobileUITests/StoreFilmTests.swift)"
    [[ -n "$copied" ]]
    printf '%s' "$copied" | LC_ALL=en_US.UTF-8 xcrun simctl pbcopy "$device"
fi
status=0
TEST_RUNNER_PESTO_STORE_SET_SIM="$device" TEST_RUNNER_PESTO_SOURCE_ICONS_DIR="$work/source-icons" xcodebuild -project Pesto.xcodeproj -scheme PestoMobile -configuration Debug \
    -derivedDataPath .build/xcode-ios-app -destination "platform=iOS Simulator,id=$device" \
    -parallel-testing-enabled NO -resultBundlePath "$work/result.xcresult" "${only[@]}" test >>"$work/test.log" 2>&1 || status=$?
grep -E "error:|Test Case .*(passed|failed|skipped)" "$work/test.log" | cut -c1-300 | sort -u || true
ls "$output"
echo "$work"
exit "$status"
