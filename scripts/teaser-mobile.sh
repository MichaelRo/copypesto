#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Captures unified Genoa-trip iPhone and iPad frames (light and dark) on disposable Simulators
# and exports them into copypesto-website/video/teaser/public/frames/mobile/{light,dark}/.
#   scripts/teaser-mobile.sh [--website DIR]
set -euo pipefail
source "$(dirname "$0")/lib-lock.sh"
take_locks heavy -- "$@"
cd "$(dirname "$0")/.."

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
website="${PESTO_WEBSITE:-}"
while [ $# -gt 0 ]; do
  case "$1" in
    --website)
      [ $# -ge 2 ] || { echo "teaser-mobile.sh: --website requires a directory" >&2; exit 2; }
      website="$2"; shift 2 ;;
    *) echo "teaser-mobile.sh: unknown option $1" >&2; exit 2 ;;
  esac
done
if [ -z "$website" ]; then
  for candidate in ../copypesto-website "$HOME/Projects/copypesto-website"; do
    [ -d "$candidate/video/teaser" ] && website="$candidate" && break
  done
fi
[ -d "$website/video/teaser" ] || {
  echo "teaser-mobile.sh: the website checkout is not found. Pass --website DIR or set PESTO_WEBSITE." >&2
  exit 2
}

derived="$PWD/.build/xcode-ios-app"
work="$(mktemp -d "${TMPDIR:-/tmp}/pesto-teaser-mobile.XXXXXXXX")"
devices=()

cleanup() {
  for device in "${devices[@]+${devices[@]}}"; do
    xcrun simctl shutdown "$device" >/dev/null 2>&1 || true
    xcrun simctl delete "$device" >/dev/null 2>&1 || true
  done
  rm -rf "$work"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

runtime="$(scripts/pick-ios-simulator.sh --runtime)"
[ -n "$runtime" ] || { echo "teaser-mobile.sh: no available iOS Simulator runtime found." >&2; exit 1; }

phone_type="$(scripts/pick-ios-simulator.sh --device-type '^iPhone [0-9]+ Pro Max$' --runtime-id "$runtime")"
[ -n "$phone_type" ] || phone_type="$(scripts/pick-ios-simulator.sh --device-type '^iPhone [0-9]+ Pro$' --runtime-id "$runtime")"
pad_type="$(scripts/pick-ios-simulator.sh --device-type '^iPad Pro 13-inch' --runtime-id "$runtime")"
[ -n "$pad_type" ] || pad_type="$(scripts/pick-ios-simulator.sh --device-type '^iPad Pro' --runtime-id "$runtime")"
[ -n "$phone_type" ] && [ -n "$pad_type" ] || {
  echo "teaser-mobile.sh: missing iPhone or iPad Simulator device type." >&2
  exit 1
}

phone_udid="$(xcrun simctl create "Pesto Teaser iPhone" "$phone_type" "$runtime")"
devices+=("$phone_udid")
pad_udid="$(xcrun simctl create "Pesto Teaser iPad" "$pad_type" "$runtime")"
devices+=("$pad_udid")

echo "building PestoMobileUITests once..."
xcodebuild -project Pesto.xcodeproj -scheme PestoMobile -configuration Debug \
  -destination "platform=iOS Simulator,id=$phone_udid" \
  -derivedDataPath "$derived" \
  CODE_SIGNING_ALLOWED=NO \
  build-for-testing >"$work/build.log" 2>&1 || {
    tail -n 30 "$work/build.log" >&2
    exit 1
  }

export_attachments() {
  local result="$1"
  local dest="$2"
  local expected="$3"
  local extract="$work/extract-$(basename "$result" .xcresult)"
  mkdir -p "$extract" "$dest"
  xcrun xcresulttool export attachments --path "$result" --output-path "$extract" >/dev/null
  python3 - "$extract" "$dest" "$expected" <<'PY'
import json, pathlib, shutil, sys
extract, dest, expected = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2]), set(sys.argv[3].split())
manifest = json.loads((extract / "manifest.json").read_text())
found = set()
for test in manifest:
    for item in test.get("attachments", []):
        name = item["suggestedHumanReadableName"].split("_0_")[0]
        exported = item["exportedFileName"]
        if name in expected and exported.endswith(".png"):
            if pathlib.Path(exported).name != exported:
                raise SystemExit(f"teaser-mobile.sh: invalid attachment filename {exported!r}")
            src = (extract / exported).resolve()
            if not src.is_relative_to(extract.resolve()):
                raise SystemExit(f"teaser-mobile.sh: attachment escapes extract dir: {exported!r}")
            target = dest / f"{name}.png"
            if target.is_symlink():
                raise SystemExit(f"teaser-mobile.sh: refusing to overwrite symlink {target}")
            shutil.copyfile(src, target)
            found.add(name)
missing = expected - found
if missing:
    raise SystemExit(f"teaser-mobile.sh: missing attachments: {', '.join(sorted(missing))}")
PY
}

for mode in light dark; do
  dest="$website/video/teaser/public/frames/mobile/$mode"
  mkdir -p "$dest"
  if [ "$mode" = dark ]; then
    export TEST_RUNNER_PESTO_TEASER_MODE=dark
    ui_appearance=dark
  else
    unset TEST_RUNNER_PESTO_TEASER_MODE
    ui_appearance=light
  fi

  for pair in "iphone:$phone_udid:test_onIPhone_teaserFrames:mobile-iphone-library mobile-iphone-search" \
              "ipad:$pad_udid:test_onIPad_teaserFrames:mobile-ipad-library"; do
    IFS=: read -r kind udid test_name expected <<<"$pair"
    echo "capturing $kind ($mode)..."
    xcrun simctl bootstatus "$udid" -b >/dev/null 2>&1
    xcrun simctl ui "$udid" appearance "$ui_appearance"
    xcrun simctl status_bar "$udid" override --time "9:41" --batteryState charged --batteryLevel 100 --wifiBars 3 --cellularBars 4 >/dev/null 2>&1 || true
    result="$work/$kind-$mode.xcresult"
    rm -rf "$result"
    xcodebuild -project Pesto.xcodeproj -scheme PestoMobile -configuration Debug \
      -destination "platform=iOS Simulator,id=$udid" \
      -derivedDataPath "$derived" \
      CODE_SIGNING_ALLOWED=NO \
      -only-testing:"PestoMobileUITests/TeaserMobileFramesTests/$test_name" \
      -resultBundlePath "$result" \
      test-without-building >"$work/$kind-$mode.log" 2>&1 || {
        tail -n 30 "$work/$kind-$mode.log" >&2
        exit 1
      }
    export_attachments "$result" "$dest" "$expected"
    xcrun simctl shutdown "$udid" >/dev/null 2>&1 || true
  done
done

commit="$(git rev-parse --short HEAD)$(git diff --quiet HEAD -- Sources Tests || echo '+uncommitted')"
printf '%s\n' "$commit" >"$website/video/teaser/MOBILE-FRAMES-SOURCE"
echo "mobile teaser frames exported to $website/video/teaser/public/frames/mobile/ (app commit $commit)."
