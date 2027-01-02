#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Captures the screens inside the App Store pictures on a Simulator of its own:
# scripts/store-set.sh <iphone|ipad> <folder> [test...]
set -euo pipefail
source "$(dirname "$0")/lib-lock.sh"
take_locks heavy -- "$@"
cd "$(dirname "$0")/.."
kind="${1:?iphone or ipad}"
output="${2:?a folder for the pictures}"
shift 2
mkdir -p "$output" .build
output="$(cd "$output" && pwd)"
source scripts/store-simulator.sh
make generate >"$work/generate.log"
swift scripts/export-marketing-app-icons.swift "$work/source-icons" >"$work/icons.log" 2>&1 || true
only=()
for name in "${@:-}"; do only+=("-only-testing:PestoMobileUITests/StoreSetTests${name:+/$name}"); done
status=0
# The test holds a clip in the air and cannot take a picture meanwhile, so the picture is taken here.
(
    until grep -q "store-set: holding" "$work/test.log" 2>/dev/null; do kill -0 $$ 2>/dev/null || exit 0; sleep 0.1; done
    sleep 5.5
    xcrun simctl io "$device" screenshot "$output/drag.png"
) >/dev/null 2>&1 &
helper=$!
TEST_RUNNER_PESTO_STORE_SET_SIM="$device" TEST_RUNNER_PESTO_SOURCE_ICONS_DIR="$work/source-icons" xcodebuild -project Pesto.xcodeproj -scheme PestoMobile -configuration Debug \
    -derivedDataPath .build/xcode-ios-app -destination "platform=iOS Simulator,id=$device" \
    -parallel-testing-enabled NO -resultBundlePath "$work/result.xcresult" "${only[@]}" test >"$work/test.log" 2>&1 || status=$?
grep -E "error:|Test Case .*(passed|failed|skipped)" "$work/test.log" | cut -c1-300 | sort -u || true
xcrun xcresulttool export attachments --path "$work/result.xcresult" --output-path "$work/pictures"
python3 - "$work/pictures" "$output" "$kind" <<'PY'
import json, pathlib, shutil, struct, subprocess, sys
source, output = map(pathlib.Path, sys.argv[1:3])
sideways = sys.argv[3] == "ipad"
for test in json.loads((source / "manifest.json").read_text()):
    for item in test["attachments"]:
        name = item["suggestedHumanReadableName"].split("_")[0]
        if name.split("-")[0] in {"library", "search", "secrets", "synced", "snippet", "keyboard", "drag", "widget", "autofill", "artwork", "share"}:
            shutil.copy(source / item["exportedFileName"], output / f"{name}.png")
            width, height = struct.unpack(">II", (output / f"{name}.png").read_bytes()[16:24])
            # An iPad held sideways still gives its picture upright.
            if sideways and width < height:
                subprocess.run(["sips", "-r", "270", output / f"{name}.png"], check=True, capture_output=True)
for file in output.glob("*.png"):
    # The pixels are upright; a note about how the device was held would turn them again.
    data, kept, at = file.read_bytes(), b"\x89PNG\r\n\x1a\n", 8
    while at < len(data):
        end = at + 12 + int.from_bytes(data[at : at + 4], "big")
        if data[at + 4 : at + 8] != b"eXIf":
            kept += data[at:end]
        at = end
    file.write_bytes(kept)
    print(file)
PY
echo "$work"
exit "$status"
