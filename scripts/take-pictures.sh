#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Retakes every picture of the README, the guide and the website from one build, without the full gate:
# the documentation screenshots into docs/images, the website screenshots into .build/marketing, and the app commit
# into docs/images/SOURCE and .build/marketing/SOURCE. Run by `make pictures`; docs/pictures.md is the map.
set -euo pipefail
cd "$(dirname "$0")/.."

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
if pgrep -x Pesto >/dev/null; then
  echo "take-pictures.sh: Pesto is running. Quit it and run this again." >&2
  exit 2
fi

run="$(date +%Y%m%d-%H%M%S)"
shots=".build/ui-screenshots/$run"
raw=".build/pictures/$run"
result="$raw/doc.xcresult"
mkdir -p "$raw" "$shots"
rm -f .build/marketing/SOURCE .build/app-store/raw/SOURCE

TEST_SIGN_ARGS=()
if [[ -n "${CI:-}" ]] || ! security find-identity -v -p codesigning 2>/dev/null | grep -q "Apple Development"; then
  TEST_SIGN_ARGS=(CODE_SIGN_IDENTITY=- CODE_SIGNING_ALLOWED=YES CODE_SIGNING_REQUIRED=YES CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM=)
fi

xcodebuild_test() {
  xcodebuild -project Pesto.xcodeproj -scheme Pesto -configuration Debug -destination 'platform=macOS' \
    -derivedDataPath .build/xcode \
    ${TEST_SIGN_ARGS[@]+"${TEST_SIGN_ARGS[@]}"} \
    "$@" test
}

# A failing test must not stop the pictures that were taken from being exported; the run still ends with its status.
status=0
doc_suites=(DocScreenshotTests SnippetSuggestionsTests SettingsFlowTests AboutWindowTests
  HistoryLockTests OnboardingAndStatesTests ThemeSettingsTests ThemeShelfTests SettingsReorganisationTests)
only=()
for suite in "${doc_suites[@]}"; do only+=("-only-testing:PestoUITests/$suite"); done
only+=("-only-testing:PestoUITests/SettingsPolishTests/test_whenLegacyMediaSkippingIsEnabled_thenStrictIsSelectedAndCanBeChanged")
TEST_RUNNER_PESTO_SCREENSHOT_DIR="$PWD/$shots" xcodebuild_test "${only[@]}" -resultBundlePath "$result" \
  >"$raw/doc.log" 2>&1 || status=$?

xcrun xcresulttool export attachments --path "$result" --output-path "$raw/attachments" >/dev/null 2>&1 || true
python3 - "$raw/attachments" "$shots" <<'PY'
import json, os, re, shutil, sys
raw, out = sys.argv[1], sys.argv[2]
for test in json.load(open(os.path.join(raw, "manifest.json"))):
    test_name = re.sub(r"[^A-Za-z0-9_]", "", test.get("testIdentifier", "test").split("/")[-1])
    for att in test.get("attachments", []):
        name = att.get("suggestedHumanReadableName", "")
        src = os.path.join(raw, att["exportedFileName"])
        if not src.endswith(".png") or name.startswith(("Debug description", "App UI hierarchy", "UI Snapshot")):
            continue
        os.makedirs(os.path.join(out, test_name), exist_ok=True)
        shutil.copyfile(src, os.path.join(out, test_name, re.sub(r"_0_[0-9A-F-]{36}(\.\w+)?$", "", name) + ".png"))
PY
rm -rf "$raw/attachments"
scripts/export-doc-images.sh "$shots"
swift scripts/make-installer-image.swift

marketing_result="$raw/marketing.xcresult"
xcodebuild_test -only-testing:PestoUITests/MarketingScreenshotTests -resultBundlePath "$marketing_result" \
  >"$raw/marketing.log" 2>&1 || status=$?
scripts/export-marketing-images.sh "$marketing_result" complete || status=$?

# The website's pictures of the iPhone and iPad app go to .build/app-store/raw (docs/pictures.md). A missing simulator or a failing run skips them, and the Mac pictures above stand.
store_pictures() {
  local name="$1" fallback_runtime_family="$2" udid
  udid="$(xcrun simctl list devices available -j | python3 -c '
import json, sys
name = sys.argv[1]
for runtime, devices in sorted(json.load(sys.stdin)["devices"].items(), reverse=True):
    for device in devices:
        if device["name"] == name and device.get("isAvailable", True):
            print(device["udid"]); raise SystemExit
' "$name")"
  if [[ -z "$udid" ]]; then
    local runtime type
    runtime="$(xcrun simctl list runtimes available -j | python3 -c '
import json, sys
found = [r["identifier"] for r in json.load(sys.stdin)["runtimes"] if r["identifier"].startswith("com.apple.CoreSimulator.SimRuntime.iOS")]
print(sorted(found)[-1] if found else "")')"
    type="com.apple.CoreSimulator.SimDeviceType.${name//[ ()]/-}"
    type="${type//--/-}"; type="${type%-}"
    [[ -n "$runtime" ]] && udid="$(xcrun simctl create "$name" "$type" "$runtime" 2>/dev/null || true)"
  fi
  if [[ -z "$udid" ]]; then
    echo "take-pictures.sh: no $name simulator (and none could be made); its pictures are skipped." >&2
    return 1
  fi
  local result="$raw/store-$fallback_runtime_family.xcresult"
  xcrun simctl bootstatus "$udid" -b >/dev/null 2>&1 || true
  xcrun simctl status_bar "$udid" override --batteryState discharging --batteryLevel 100 --cellularBars 4 --wifiBars 3 || true
  # An iPad shows the date, so the day is always the same (as in store-simulator.sh).
  local clock="9:41"
  [[ "$fallback_runtime_family" == iphone ]] || clock="2026-09-15T09:41:00.000$(date -j -f %Y-%m-%d 2026-09-15 +%z | sed -E 's/([0-9]{2})$/:\1/')"
  xcrun simctl status_bar "$udid" override --time "$clock" || true
  local code=0
  xcodebuild -project Pesto.xcodeproj -scheme PestoMobile -derivedDataPath .build/xcode-ios-app \
    -destination "platform=iOS Simulator,id=$udid" -only-testing:PestoMobileUITests/StoreScreenshotTests \
    -resultBundlePath "$result" test >"$raw/store-$fallback_runtime_family.log" 2>&1 || code=$?
  local ext_result="$raw/store-ext-$fallback_runtime_family.xcresult"
  xcodebuild -project Pesto.xcodeproj -scheme PestoMobile -derivedDataPath .build/xcode-ios-app \
    -destination "platform=iOS Simulator,id=$udid" -only-testing:PestoMobileTests/StoreExtensionScreenshotTests \
    -resultBundlePath "$ext_result" test >"$raw/store-ext-$fallback_runtime_family.log" 2>&1 || code=$?
  xcrun simctl status_bar "$udid" clear || true
  xcrun xcresulttool export attachments --path "$result" --output-path "$raw/store-$fallback_runtime_family" >/dev/null 2>&1 || true
  xcrun xcresulttool export attachments --path "$ext_result" --output-path "$raw/store-ext-$fallback_runtime_family" >/dev/null 2>&1 || true
  python3 - "$raw/store-$fallback_runtime_family" "$raw/store-ext-$fallback_runtime_family" .build/app-store/raw <<'PY'
import json, os, re, shutil, sys
out = sys.argv[-1]
os.makedirs(out, exist_ok=True)
for raw in sys.argv[1:-1]:
    manifest = os.path.join(raw, "manifest.json")
    if os.path.exists(manifest):
        for test in json.load(open(manifest)):
            for att in test.get("attachments", []):
                name = re.sub(r"_0_[0-9A-F-]{36}(\.\w+)?$", "", att.get("suggestedHumanReadableName", ""))
                src = os.path.join(raw, att["exportedFileName"])
                if name.startswith("ios-store-") and src.endswith(".png"):
                    shutil.copyfile(src, os.path.join(out, name + ".png"))
PY
  rm -rf "$raw/store-$fallback_runtime_family" "$raw/store-ext-$fallback_runtime_family"
  return "$code"
}

rm -rf .build/app-store/raw
mkdir -p .build/app-store/raw
iphone_sim="iPhone 18 Pro Max"
if ! xcrun simctl list devices available | grep -qF "$iphone_sim ("; then
  iphone_sim="iPhone 17 Pro Max"
fi
mobile_status=0
store_pictures "$iphone_sim" iphone || mobile_status=$?
store_pictures "iPad Pro 13-inch (M5)" ipad || mobile_status=$?
# The keyboard, the widget and the filled-in snippet, where a person meets them: in the Simulator's Messages and on its Home Screen.
for appearance in light dark; do
  set="$raw/set-$appearance"
  PESTO_STORE_APPEARANCE="$appearance" scripts/store-set.sh iphone "$set" test_keyboard test_widget test_snippet \
    >"$raw/set-$appearance.log" 2>&1 || { mobile_status=$?; continue; }
  dark=""; web="-web-light"
  if [[ "$appearance" == dark ]]; then dark="-dark"; web="-dark"; fi
  cp "$set/keyboard-inserted-1.png" ".build/app-store/raw/ios-store-iphone-02-keyboard$dark.png"
  swift scripts/name-chat.swift ".build/app-store/raw/ios-store-iphone-02-keyboard$dark.png" "$appearance" Nonna || mobile_status=$?
  cp "$set/widget.png" ".build/app-store/raw/ios-store-iphone-04-widget$dark.png"
  cp "$set/snippet-filled.png" ".build/app-store/raw/ios-store-iphone-07-snippet-fill$web.png"
done
# The README's and the guide's pictures of the iPhone and iPad.
for appearance in light dark; do
  dark=""; web="-web-light"
  if [[ "$appearance" == dark ]]; then dark="-dark"; web="-dark"; fi
  shots=.build/app-store/raw
  swift scripts/make-phone-row.swift "docs/images/iphone-$appearance.png" "$appearance" \
    "$shots/ios-store-iphone-01-library$web.png" "$shots/ios-store-iphone-02-keyboard$dark.png" \
    "$shots/ios-store-iphone-04-widget$dark.png" || mobile_status=$?
  sips --resampleWidth 1800 "$shots/ios-store-ipad-01-library$web.png" --out "docs/images/ipad-$appearance.png" >/dev/null || mobile_status=$?
done
if [[ "$mobile_status" != 0 ]]; then status="$mobile_status"; fi
node scripts/render-app-store-artwork.mjs || status=$?
echo "iPhone and iPad pictures in .build/app-store/raw"

stamp="commit $(git rev-parse HEAD)"
[[ -z "$(git status --porcelain --untracked-files=no -- Sources Tests Pesto.yml)" ]] || stamp="$stamp dirty"
if [[ "$status" == 0 ]]; then
  echo "$stamp" > docs/images/SOURCE
  echo "$stamp" > .build/marketing/SOURCE
  echo "$stamp" > .build/app-store/raw/SOURCE
  echo "pictures taken from $stamp (logs in $raw)"
else
  echo "picture run was incomplete (logs in $raw)" >&2
fi
exit "$status"
