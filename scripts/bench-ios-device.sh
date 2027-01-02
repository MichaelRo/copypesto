#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Runs Pesto's isolated iOS/iPadOS smoothness benchmarks (`MobileScrollPerformanceTests`) in Profile (-O) mode on a
# connected physical iPhone or iPad, without touching personal clip history, Keychain keys, or iCloud Drive.
#
# Usage:
#   scripts/bench-ios-device.sh                         # lists connected devices, or runs on the only connected device
#   DEVICE="Alex's iPhone" scripts/bench-ios-device.sh
#   DEVICE_ID=<udid> TRACE=1 scripts/bench-ios-device.sh
#
# Environment variables:
#   DEVICE             Device name (as shown by `xcrun devicectl list devices`)
#   DEVICE_ID          Exact device UDID (preferred when multiple devices are connected)
#   APPLE_TEAM_ID      10-character Apple Team ID (auto-detected from installed signing identities if unset)
#   TESTS              Optional test filter (default: PestoMobileUITests/MobileScrollPerformanceTests)
#   TRACE=1            Also record an Instruments "Animation Hitches" .trace you can open in Xcode Instruments
#   PESTO_BENCH_CONFIRM=1  Skip the interactive safety prompt about replacing an App Store binary with Profile
set -euo pipefail
source "$(dirname "$0")/lib-lock.sh"
take_locks heavy -- "$@"
cd "$(dirname "$0")/.."

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
TEAM="${APPLE_TEAM_ID:-$(security find-identity -v -p codesigning 2>/dev/null | awk 'match($0, /\([A-Z0-9]{10}\)/) { print substr($0, RSTART+1, 10); exit }' || true)}"
if [[ ! "$TEAM" =~ ^[A-Z0-9]{10}$ ]]; then
  echo "error: APPLE_TEAM_ID is missing or invalid ('$TEAM'). Pass APPLE_TEAM_ID=XXXXXXXXXX." >&2
  exit 1
fi

# Discover connected physical iOS/iPadOS devices via devicectl.
JSON_TMP="$(mktemp "${TMPDIR:-/tmp}/pesto-devices.XXXXXX")"
trap 'rm -f "$JSON_TMP"' EXIT
xcrun devicectl list devices --json-output "$JSON_TMP" >/dev/null 2>&1 || true

RESOLVED="$(python3 - "$JSON_TMP" "${DEVICE_ID:-}" "${DEVICE:-}" <<'PY'
import json, sys
path, want_id, want_name = sys.argv[1], sys.argv[2], sys.argv[3]
try:
    data = json.load(open(path))
except Exception:
    print("ERR\tCould not list devices via xcrun devicectl")
    sys.exit(0)
devices = []
for d in data.get("result", {}).get("devices", []):
    hw = d.get("hardwareProperties", {})
    if hw.get("platform") != "iOS":
        continue
    conn = d.get("connectionProperties", {})
    if conn.get("tunnelState") in ("unavailable", "disconnected") and not conn.get("transportType"):
        continue
    udid = hw.get("udid") or d.get("identifier", "")
    name = d.get("deviceProperties", {}).get("name") or hw.get("marketingName") or udid
    model = hw.get("marketingName") or hw.get("productType") or "iOS device"
    osv = d.get("deviceProperties", {}).get("osVersionNumber") or ""
    devices.append((udid, name, model, osv))

if not devices:
    print("NONE\tNo connected physical iPhone or iPad found. Plug in and unlock your device first.")
    sys.exit(0)

if want_id:
    matches = [d for d in devices if d[0] == want_id]
elif want_name:
    matches = [d for d in devices if d[1] == want_name]
elif len(devices) == 1:
    matches = devices
else:
    print("MULTI\t" + "\n".join(f"  {u}  {n} ({m}, iOS {v})" for u, n, m, v in devices))
    sys.exit(0)

if not matches:
    print("NOTFOUND\tNo matching device. Connected devices:\n" + "\n".join(f"  {u}  {n} ({m}, iOS {v})" for u, n, m, v in devices))
    sys.exit(0)

u, n, m, v = matches[0]
print(f"OK\t{u}\t{n}\t{m}\t{v}")
PY
)"

STATUS="${RESOLVED%%	*}"
REST="${RESOLVED#*	}"
case "$STATUS" in
  OK)
    IFS=$'\t' read -r UDID DEV_NAME DEV_MODEL DEV_OS <<< "$REST"
    ;;
  *)
    echo "$REST" >&2
    exit 1
    ;;
esac

echo "Target device: $DEV_NAME ($DEV_MODEL, iOS $DEV_OS, UDID $UDID)"
echo ""
echo "Data & iCloud safety:"
echo "  - Runs in -UITestMode with a throwaway temp directory, isolated UserDefaults, in-memory keys,"
echo "    and zero iCloud Drive / sync folder access. Your personal clips and iCloud sync are NOT touched."
echo "  - test_21 (live PestoKeyboard) uses a separate, auto-expiring (240 s) bench-quick-insert/ folder"
echo "    and distinct non-syncing bench Keychain item (quickInsertBenchKey) cleaned up in teardown."
echo "  - Note: because iOS identifies apps by bundle ID (net.copypesto.pesto), replacing an App Store"
echo "    install with a Development-signed Profile build may require uninstalling the App Store copy"
echo "    first (make sure iCloud sync or a backup is current before uninstalling, then reinstall after)."
echo ""
if [[ "${PESTO_BENCH_CONFIRM:-0}" != "1" ]]; then
  if [[ -t 0 ]]; then
    read -r -p "Continue benchmarking on '$DEV_NAME'? [y/N] " reply
    [[ "$reply" =~ ^[Yy]$ ]] || { echo "Cancelled."; exit 0; }
  else
    echo "Pass PESTO_BENCH_CONFIRM=1 to run non-interactively." >&2
    exit 2
  fi
fi

STAMP="$(date +%Y%m%d-%H%M%S)"
OUT_DIR=".build/ios-device-bench/$STAMP"
mkdir -p "$OUT_DIR"
RESULT_BUNDLE="$OUT_DIR/MobileScrollPerformance.xcresult"
TEST_FILTER="${TESTS:-PestoMobileUITests/MobileScrollPerformanceTests}"

APPLE_TEAM_ID="$TEAM" make generate >/dev/null

echo "Building PestoMobile + $TEST_FILTER in Profile (-O) configuration..."
xcodebuild build-for-testing \
  -project Pesto.xcodeproj \
  -scheme PestoMobileBench \
  -configuration Profile \
  -destination "platform=iOS,id=$UDID" \
  -derivedDataPath .build/xcode-ios-bench \
  -allowProvisioningUpdates \
  DEVELOPMENT_TEAM="$TEAM" \
  CODE_SIGN_STYLE=Automatic \
  2>&1 | tee "$OUT_DIR/build.log"

TRACE_PID=""
if [[ "${TRACE:-0}" == "1" ]]; then
  TRACE_PATH="$OUT_DIR/AnimationHitches.trace"
  echo "Recording Instruments Animation Hitches trace to $TRACE_PATH..."
  xcrun xctrace record \
    --template 'Animation Hitches' \
    --device "$UDID" \
    --all-processes \
    --time-limit "${TRACE_LIMIT:-90s}" \
    --output "$TRACE_PATH" >"$OUT_DIR/xctrace.log" 2>&1 &
  TRACE_PID=$!
  trap '[[ -n "$TRACE_PID" ]] && kill -INT "$TRACE_PID" 2>/dev/null || true; rm -f "$JSON_TMP"' EXIT
fi

ONLY_TESTING_ARGS=()
read -ra FILTERS <<< "$TEST_FILTER"
for filter in "${FILTERS[@]}"; do
  ONLY_TESTING_ARGS+=("-only-testing:$filter")
done

echo "Running $TEST_FILTER on $DEV_NAME..."
TEST_STATUS=0
xcodebuild test-without-building \
  -project Pesto.xcodeproj \
  -scheme PestoMobileBench \
  -configuration Profile \
  -destination "platform=iOS,id=$UDID" \
  -derivedDataPath .build/xcode-ios-bench \
  "${ONLY_TESTING_ARGS[@]}" \
  -resultBundlePath "$RESULT_BUNDLE" \
  2>&1 | tee "$OUT_DIR/xcodebuild.log" || TEST_STATUS=$?

if [[ -n "$TRACE_PID" ]]; then
  kill -INT "$TRACE_PID" 2>/dev/null || true
  for _ in $(seq 1 20); do
    kill -0 "$TRACE_PID" 2>/dev/null || break
    sleep 1
  done
  if kill -0 "$TRACE_PID" 2>/dev/null; then
    echo "warning: xctrace did not finalize within 20s; terminating (known DTServiceHub hang)" >&2
    kill -TERM "$TRACE_PID" 2>/dev/null || true
  fi
  wait "$TRACE_PID" 2>/dev/null || true
  TRACE_PID=""
  echo "Saved Instruments trace: $OUT_DIR/AnimationHitches.trace"
fi

echo ""
echo "=== Smoothness Summary ($DEV_NAME, $DEV_MODEL, iOS $DEV_OS) ==="
grep -E "Test Case '-\[PestoMobileUITests\.MobileScrollPerformanceTests|measured \[|KEYBOARD_BENCH|LIVE_KB_|IOS_BENCH_CONTEXT" "$OUT_DIR/xcodebuild.log" \
  | tee "$OUT_DIR/summary.txt" || true
echo ""
echo "Full artifacts saved in: $OUT_DIR"
echo "Open .xcresult in Xcode: open $RESULT_BUNDLE"
if [[ "${TRACE:-0}" == "1" ]]; then
  echo "Open Instruments trace:  open $OUT_DIR/AnimationHitches.trace"
fi
exit "$TEST_STATUS"
