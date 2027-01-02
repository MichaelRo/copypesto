#!/bin/bash
# SPDX-License-Identifier: MIT
# Ultra-fast sustained one-way shelf browse benchmark on macOS (macOS equivalent of iOS `test_22`).
# Drives the shelf continuously forward across 5,000 complicated `RealisticSeed` clips without reversing,
# measuring scroll travel, time-ordered Q1..Q4 frame cadence (`scroll_cadence.py --quartiles --where`),
# and non-suspending Main + `PestoImageDecoder.xpc` physical footprint (`proc_pid_rusage`) before, mid-scroll,
# and post-scroll.
#
#   scripts/bench-sustained.sh [sweeps] [seed]   # default 60 sweeps, realistic (PESTO_UITEST_REALISTIC_COUNT=5000)
set -euo pipefail
source "$(dirname "$0")/lib-lock.sh"
take_locks heavy screen -- "$@"
HERE="$(cd "$(dirname "$0")" && pwd)"
cd "$HERE/.."
source scripts/uitest-command.sh
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
SWEEPS=${1:-60}
SEED=${2:-realistic}
if ! [[ "$SWEEPS" =~ ^[1-9][0-9]*$ ]]; then
  echo "bench-sustained: sweeps must be a positive integer (got '$SWEEPS')" >&2
  exit 2
fi
export PESTO_UITEST_REALISTIC_COUNT=${PESTO_UITEST_REALISTIC_COUNT:-5000}
IDENTITY="Pesto Development"
OUT=$(mktemp -d)
PID=""
SCROLL_PID=""
cleanup() {
  if [[ -n "$SCROLL_PID" ]]; then
    kill "$SCROLL_PID" 2>/dev/null || true
    wait "$SCROLL_PID" 2>/dev/null || true
    SCROLL_PID=""
  fi
  if [[ -n "$PID" ]]; then
    kill "$PID" 2>/dev/null || true
    wait "$PID" 2>/dev/null || true
    PID=""
  fi
  rm -rf "$OUT"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

if pgrep -x Pesto >/dev/null; then
  echo "bench-sustained: a Pesto is running; quit it first (two at once spoil each other)" >&2
  exit 1
fi

if [[ "${PESTO_SKIP_PROFILE_BUILD:-0}" != "1" ]]; then
  make generate >/dev/null
  if ! xcodebuild -project Pesto.xcodeproj -scheme Pesto -configuration Profile -destination 'platform=macOS' \
    -derivedDataPath .build/xcode-profile CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build >"$OUT/build.log" 2>&1; then
    echo "bench-sustained: Profile build failed:" >&2
    tail -20 "$OUT/build.log" >&2
    exit 1
  fi
fi

APP="$OUT/Pesto.app"
ditto .build/xcode-profile/Build/Products/Profile/Pesto.app "$APP"
rm -rf "$APP"/Contents/PlugIns/*.xctest "$APP"/Contents/PlugIns/*.xctest.dSYM
codesign -f -s "$IDENTITY" "$APP/Contents/Frameworks/PestoCore.framework" >/dev/null 2>&1
codesign -f -s "$IDENTITY" --entitlements Sources/MediaHelper/PestoMediaHelper.entitlements \
  "$APP/Contents/XPCServices/PestoMediaHelper.xpc" >/dev/null 2>&1
codesign -f -s "$IDENTITY" --entitlements Sources/ImageDecoder/PestoImageDecoder.entitlements \
  "$APP/Contents/XPCServices/PestoImageDecoder.xpc" >/dev/null 2>&1
codesign -f -s "$IDENTITY" --entitlements Sources/Controls/PestoControls.entitlements \
  "$APP/Contents/PlugIns/PestoControls.appex" >/dev/null 2>&1
codesign -f -s "$IDENTITY" --entitlements Sources/Resources/Pesto.entitlements "$APP" >/dev/null 2>&1

swiftc -O "$HERE/profile-scroll/scroll.swift" -o "$OUT/scroll"

# Non-suspending physical footprint reader via proc_pid_rusage (RUSAGE_INFO_V4). Unlike `vmmap -summary`, this never
# calls `task_suspend` on the live scrolling app, so mid-scroll sampling introduces zero frame stalls.
sample_footprint_mb() {
  local target_pid="$1"
  [[ -n "$target_pid" ]] || { echo "0.0MB"; return 0; }
  python3 - "$target_pid" <<'PY' 2>/dev/null || echo "0.0MB"
import ctypes, sys
pid = int(sys.argv[1])
lib = ctypes.CDLL("/usr/lib/libSystem.B.dylib")
class RUsageInfoV4(ctypes.Structure):
    _fields_ = [
        ("ri_uuid", ctypes.c_uint8 * 16),
        ("ri_user_time", ctypes.c_uint64),
        ("ri_system_time", ctypes.c_uint64),
        ("ri_pkg_idle_wkups", ctypes.c_uint64),
        ("ri_interrupt_wkups", ctypes.c_uint64),
        ("ri_pageins", ctypes.c_uint64),
        ("ri_wired_size", ctypes.c_uint64),
        ("ri_resident_size", ctypes.c_uint64),
        ("ri_phys_footprint", ctypes.c_uint64),
        ("ri_proc_start_abstime", ctypes.c_uint64),
        ("ri_proc_exit_abstime", ctypes.c_uint64),
        ("ri_child_user_time", ctypes.c_uint64),
        ("ri_child_system_time", ctypes.c_uint64),
        ("ri_child_pkg_idle_wkups", ctypes.c_uint64),
        ("ri_child_interrupt_wkups", ctypes.c_uint64),
        ("ri_child_pageins", ctypes.c_uint64),
        ("ri_child_elapsed_abstime", ctypes.c_uint64),
        ("ri_diskio_bytesread", ctypes.c_uint64),
        ("ri_diskio_byteswritten", ctypes.c_uint64),
        ("ri_cpu_time_qos_default", ctypes.c_uint64),
        ("ri_cpu_time_qos_maintenance", ctypes.c_uint64),
        ("ri_cpu_time_qos_background", ctypes.c_uint64),
        ("ri_cpu_time_qos_utility", ctypes.c_uint64),
        ("ri_cpu_time_qos_legacy", ctypes.c_uint64),
        ("ri_cpu_time_qos_user_initiated", ctypes.c_uint64),
        ("ri_cpu_time_qos_user_interactive", ctypes.c_uint64),
        ("ri_billed_system_time", ctypes.c_uint64),
        ("ri_serviced_system_time", ctypes.c_uint64),
        ("ri_logical_writes", ctypes.c_uint64),
        ("ri_lifetime_max_phys_footprint", ctypes.c_uint64),
        ("ri_instructions", ctypes.c_uint64),
        ("ri_cycles", ctypes.c_uint64),
        ("ri_billed_energy", ctypes.c_uint64),
        ("ri_serviced_energy", ctypes.c_uint64),
        ("ri_interval_max_phys_footprint", ctypes.c_uint64),
        ("ri_runnable_time", ctypes.c_uint64),
    ]
info = RUsageInfoV4()
if lib.proc_pid_rusage(pid, 4, ctypes.byref(info)) != 0:
    print("0.0MB")
else:
    print(f"{info.ri_phys_footprint / (1024 * 1024):.1f}MB")
PY
}

# Apply Info.plist's LSEnvironment (e.g. MallocLargeCache=0) since direct binary launch bypasses LaunchServices.
BUNDLE_ENV=()
while IFS= read -r line; do
  [[ -n "$line" ]] && BUNDLE_ENV+=("$line")
done < <(python3 - "$APP/Contents/Info.plist" <<'PY'
import plistlib, sys
with open(sys.argv[1], "rb") as f:
    env = plistlib.load(f).get("LSEnvironment") or {}
for k, v in env.items():
    print(f"{k}={v}")
PY
)

W="$OUT/pesto-work-sustained"
mkdir -p "$W/commands"
APP_ENV=(
  "PESTO_UITEST_SESSION=sustained-$SEED"
  "PESTO_UITEST_DIR=$W"
  "PESTO_UITEST_SEED=$SEED"
  "PESTO_UITEST_REALISTIC_COUNT=$PESTO_UITEST_REALISTIC_COUNT"
  "PESTO_UITEST_ACCESSIBILITY=trusted"
  "PESTO_UITEST_DEFAULT_hasOnboarded=true"
  "PESTO_UITEST_DEFAULT_linkPreviewsEnabled=${LINK_PREVIEWS:-false}"
  "PESTO_UITEST_DEFAULT_appearanceMode=${APPEARANCE:-light}"
  "PESTO_UITEST_PERF_TIMELINE=1"
)
if [[ -n "${SHELF_SURFACE:-}" ]]; then
  APP_ENV+=("PESTO_UITEST_DEFAULT_shelfSurface=$SHELF_SURFACE")
fi
if [[ "${LINK_PREVIEWS:-false}" == "true" ]]; then
  APP_ENV+=("PESTO_UITEST_LINK_STUB_MS=${LINK_STUB_MS:-250}")
fi

env ${BUNDLE_ENV[@]+"${BUNDLE_ENV[@]}"} "${APP_ENV[@]}" "$APP/Contents/MacOS/Pesto" -UITestMode >"$OUT/app.log" 2>&1 &
PID=$!
for _ in $(seq 1 900); do
  [ -f "$W/ready.json" ] && break
  if ! kill -0 "$PID" 2>/dev/null; then
    echo "bench-sustained: Pesto exited before becoming ready:" >&2
    tail -20 "$OUT/app.log" >&2
    exit 1
  fi
  sleep 1
done
if [ ! -f "$W/ready.json" ]; then
  echo "bench-sustained: the app never became ready" >&2
  tail -20 "$OUT/app.log" >&2
  exit 1
fi
if ! ps eww -p "$PID" | grep -q "MallocLargeCache=0"; then
  echo "bench-sustained: FAIL — MallocLargeCache=0 missing from Pesto environment" >&2
  exit 1
fi
if [[ "$SEED" == "realistic" ]]; then
  SEEDED=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("seededCount", 0))' "$W/ready.json")
  if [[ "$SEEDED" -lt "$PESTO_UITEST_REALISTIC_COUNT" ]]; then
    echo "bench-sustained: expected seededCount >= $PESTO_UITEST_REALISTIC_COUNT, got $SEEDED" >&2
    exit 1
  fi
fi

uitest_command "$W" showOverlay
sleep 6

RAM_BEFORE=$(sample_footprint_mb "$PID")
XPC_BEFORE=$(sample_footprint_mb "$(pgrep -x PestoImageDecoder | head -1 || true)")
"$OUT/scroll" "$SWEEPS" --sustained >"$OUT/scroll.input" &
SCROLL_PID=$!
MID_WAIT=$((SWEEPS / 2 + 1))
sleep "$MID_WAIT"
RAM_MID=$(sample_footprint_mb "$PID")
wait "$SCROLL_PID"
SCROLL_PID=""
sleep 2
RAM_AFTER=$(sample_footprint_mb "$PID")
XPC_AFTER=$(sample_footprint_mb "$(pgrep -x PestoImageDecoder | head -1 || true)")

kill "$PID" 2>/dev/null || true
wait "$PID" 2>/dev/null || true
PID=""

echo "== sustained ($SEED, count=$PESTO_UITEST_REALISTIC_COUNT, sweeps=$SWEEPS, appearance=${APPEARANCE:-light}, surface=${SHELF_SURFACE:-solid})"
echo "footprint: before=$RAM_BEFORE (xpc $XPC_BEFORE) -> mid=$RAM_MID -> after=$RAM_AFTER (xpc $XPC_AFTER)"
TRAVEL=$(python3 - "$W/perf-timeline.tsv" <<'PY'
import re, sys
try:
    offsets = [int(m.group(1)) for line in open(sys.argv[1]) if (m := re.search(r"shelfScroll\((-?\d+)\)", line))]
except OSError:
    offsets = []
span = max(offsets) - min(offsets) if offsets else 0
print(f"{span}")
PY
)
echo "shelf scroll travel: $TRAVEL points (~$((TRAVEL / 248)) cards)"
MIN_TRAVEL=$((SWEEPS >= 10 ? 5000 : 300))
[ "$TRAVEL" -ge "$MIN_TRAVEL" ] || { echo "bench-sustained: the shelf did not scroll enough (travel $TRAVEL < $MIN_TRAVEL points)" >&2; exit 3; }
python3 "$HERE/profile-scroll/scroll_cadence.py" "$W/perf-timeline.tsv" --input "$OUT/scroll.input" --quartiles --require-quartiles --where
