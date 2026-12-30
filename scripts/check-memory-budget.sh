#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Launches a Profile build (Release with the test hooks) on the 5,000-clip "large" history, shows the shelf, lets it
# settle and fails when the app's physical footprint is over the budget in AGENTS.md (150 MB). Writes the number to
# stdout so a run records it. Needs no Accessibility and no trackpad; the Mac should be unlocked, like the UI tests.
#
#   scripts/check-memory-budget.sh [budget-in-MB] [closed|open|pictures]
#   scripts/check-memory-budget.sh --idle-cpu [max-cpu-percent]
#   scripts/check-memory-budget.sh --build-only
#
# closed: the shelf never shown. open: shown over the 5,000 text clips. pictures: shown over 300 large pictures and
# walked to its last clip, so every 480-pixel thumbnail is drawn once (P-06).
# --idle-cpu: measures 30 s idle CPU (< 0.5% default) with SyncFolderWatcher active.
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
IDLE_CPU_MODE=0
IDLE_CPU_BUDGET="0.5"
BUILD_ONLY=0
if [[ "${1:-}" == "--build-only" ]]; then
  BUILD_ONLY=1
  shift
fi
if [[ "${1:-}" == "--idle-cpu" ]]; then
  IDLE_CPU_MODE=1
  IDLE_CPU_BUDGET="${2:-0.5}"
  BUDGET_MB="150"
  SHELF="closed"
else
  BUDGET_MB="${1:-150}"
  SHELF="${2:-open}"
fi
SEED=large
[ "$SHELF" = pictures ] && SEED=pictures
[ "$SHELF" = realistic ] && SEED=realistic
DERIVED=.build/xcode-profile
APP="$DERIVED/Build/Products/Profile/Pesto.app"
OUT="$(mktemp -d)"
WORK="$OUT/pesto-memory-work"
mkdir -p "$WORK/commands" "$OUT/temp"
trap 'rm -rf "$OUT"' EXIT

if [[ "$BUILD_ONLY" == "1" || "${PESTO_SKIP_PROFILE_BUILD:-0}" != "1" ]]; then
  make generate >/dev/null
  xcodebuild -project Pesto.xcodeproj -scheme Pesto -configuration Profile -destination 'platform=macOS' \
    -derivedDataPath "$DERIVED" CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build >"$OUT/build.log" 2>&1 \
    || { tail -20 "$OUT/build.log" >&2; echo "check-memory-budget: the Profile build failed" >&2; exit 1; }
  rm -rf "$APP"/Contents/PlugIns/*.xctest "$APP"/Contents/PlugIns/*.xctest.dSYM
  codesign --force --sign - "$APP/Contents/Frameworks/PestoCore.framework" >/dev/null 2>&1
  codesign --force --sign - --entitlements Sources/MediaHelper/PestoMediaHelper.entitlements "$APP/Contents/XPCServices/PestoMediaHelper.xpc" >/dev/null 2>&1
  codesign --force --sign - --entitlements Sources/ImageDecoder/PestoImageDecoder.entitlements "$APP/Contents/XPCServices/PestoImageDecoder.xpc" >/dev/null 2>&1
  codesign --force --sign - --entitlements Sources/Controls/PestoControls.entitlements "$APP/Contents/PlugIns/PestoControls.appex" >/dev/null 2>&1
  codesign --force --sign - --entitlements Sources/Resources/Pesto.entitlements "$APP" >/dev/null 2>&1
fi
[ "$BUILD_ONLY" != 1 ] || exit 0

# Info.plist's LSEnvironment (MallocLargeCache=0) is applied by LaunchServices only; apply it here and check it took (P-02).
BUNDLE_ENV="$(/usr/libexec/PlistBuddy -c 'Print :LSEnvironment' "$APP/Contents/Info.plist" | sed -n 's/^ *\(.*\) = \(.*\)$/\1=\2/p' | tr '\n' ' ')"

PESTO_UITEST_SESSION="memory" PESTO_UITEST_DIR="$WORK" PESTO_UITEST_SEED="$SEED" PESTO_UITEST_ACCESSIBILITY=trusted \
  PESTO_UITEST_DEFAULT_hasOnboarded=true PESTO_UITEST_DEFAULT_linkPreviewsEnabled=false \
  PESTO_UITEST_DEFAULT_nsfwMode=show PESTO_UITEST_MEASURE_SYNC_IDLE="$IDLE_CPU_MODE" \
  env TMPDIR="$OUT/temp/" $BUNDLE_ENV "$APP/Contents/MacOS/Pesto" -UITestMode >"$OUT/app.log" 2>&1 &
PID=$!
trap 'kill $PID 2>/dev/null || true; rm -rf "$OUT"' EXIT
command_file() {
  local file
  file="$WORK/commands/$(printf '%020d' "$(python3 -c 'import time;print(time.monotonic_ns())')")-$(uuidgen).cmd"
  printf '%s' "$1" >"$file.tmp"
  mv "$file.tmp" "$file"
}
for _ in $(seq 1 900); do
  [ -f "$WORK/ready.json" ] && break
  kill -0 "$PID" 2>/dev/null || { tail -20 "$OUT/app.log" >&2; exit 1; }
  sleep 1
done
if [ -n "$BUNDLE_ENV" ] && ! ps eww -p "$PID" | grep -q "MallocLargeCache=0"; then
  echo "check-memory-budget: the app runs without the environment its Info.plist sets (MallocLargeCache=0)" >&2
  exit 1
fi
[ -f "$WORK/ready.json" ] || { echo "check-memory-budget: the app never became ready" >&2; exit 1; }
expected_count=5000
[ "$SEED" = pictures ] && expected_count=300
[ "$SEED" = realistic ] && expected_count="${PESTO_UITEST_REALISTIC_COUNT:-1200}"
seeded_count="$(python3 -c 'import json, sys; print(json.load(open(sys.argv[1]))["seededCount"])' "$WORK/ready.json")"
[ "$seeded_count" = "$expected_count" ] || {
  echo "check-memory-budget: seeded $seeded_count of $expected_count clips" >&2
  exit 1
}
if [ "$IDLE_CPU_MODE" = "1" ]; then
  grep -Fxq "idle benchmark sync ready" "$WORK/commands.log" || {
    echo "check-memory-budget: the test app did not start sync" >&2
    exit 1
  }
  sleep 5
  parse_cputime() {
    ps -o time= -p "$PID" | awk -F: '{
      if (NF == 3) print ($1 * 3600) + ($2 * 60) + $3;
      else if (NF == 2) print ($1 * 60) + $2;
      else print $1;
    }'
  }
  sample_wkups() {
    python3 - "$1" <<'PY'
import ctypes, sys
lib = ctypes.CDLL("/usr/lib/libSystem.B.dylib")
class RUsageV4(ctypes.Structure):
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
ru = RUsageV4()
if lib.proc_pid_rusage(int(sys.argv[1]), 4, ctypes.byref(ru)) == 0:
    print(f"{ru.ri_pkg_idle_wkups} {ru.ri_interrupt_wkups} {ru.ri_logical_writes}")
else:
    print("0 0 0")
PY
  }
  T0=$(parse_cputime)
  read -r PKG0 INT0 WR0 <<< "$(sample_wkups "$PID")"
  sleep 30
  T1=$(parse_cputime)
  read -r PKG1 INT1 WR1 <<< "$(sample_wkups "$PID")"
  [ -n "$T0" ] && [ -n "$T1" ] || { echo "check-memory-budget: could not sample app CPU" >&2; exit 1; }
  CPU_PCT=$(awk -v t0="$T0" -v t1="$T1" 'BEGIN { printf "%.3f", ((t1 - t0) / 30.0) * 100.0 }')
  PKG_RATE=$(awk -v a="$PKG0" -v b="$PKG1" 'BEGIN { printf "%.2f", (b - a) / 30.0 }')
  INT_RATE=$(awk -v a="$INT0" -v b="$INT1" 'BEGIN { printf "%.2f", (b - a) / 30.0 }')
  WR_KB=$(awk -v a="$WR0" -v b="$WR1" 'BEGIN { printf "%.1f", (b - a) / 1024.0 }')
  echo "idle-cpu: ${CPU_PCT}% over 30s with SyncFolderWatcher active (budget < ${IDLE_CPU_BUDGET}%) | pkg_idle_wkups=${PKG_RATE}/s interrupt_wkups=${INT_RATE}/s logical_writes=${WR_KB} KB"
  awk -v cpu="$CPU_PCT" -v budget="$IDLE_CPU_BUDGET" 'BEGIN { exit (cpu + 0 < budget + 0) ? 0 : 1 }' \
    || { echo "check-memory-budget: idle CPU ${CPU_PCT}% >= ${IDLE_CPU_BUDGET}%" >&2; exit 1; }
  exit 0
fi
if [ "$SHELF" != closed ]; then
  command_file showOverlay
fi
if [ "$SHELF" = pictures ] || [ "$SHELF" = realistic ]; then
  sleep 5
  command_file walkShelfToEnd
  for _ in $(seq 1 300); do [ -f "$WORK/walk-done" ] && break; sleep 1; done
  [ -f "$WORK/walk-done" ] || { echo "check-memory-budget: the shelf never reached its last clip" >&2; exit 1; }
fi
# Wait up to 40 s for background thumbnail decoding and runtime caches to settle; require 2 consecutive samples under
# budget so a transient dip cannot mask a rebound.
MB=""
PEAK_MB="0"
PASS_STREAK=0
for _ in $(seq 1 20); do
  sleep 2
  LINE="$(footprint "$PID" 2>/dev/null | grep -m1 -E 'Footprint:' || true)"
  [ -n "$LINE" ] || continue
  PARSED="$(echo "$LINE" | sed -nE 's/.*Footprint: *([0-9.]+) *([KMG]?B).*/\1 \2/p' | awk '{ if ($2=="B") print $1/1048576; else if ($2=="KB") print $1/1024; else if ($2=="GB") print $1*1024; else if ($2=="MB") print $1 }')"
  [ -n "$PARSED" ] || continue
  MB="$PARSED"
  PEAK_MB=$(awk -v cur="$MB" -v pk="$PEAK_MB" 'BEGIN { print (cur + 0 > pk + 0) ? cur : pk }')
  if awk -v mb="$MB" -v budget="$BUDGET_MB" 'BEGIN { exit (mb + 0 < budget + 0) ? 0 : 1 }'; then
    PASS_STREAK=$((PASS_STREAK + 1))
    [ "$PASS_STREAK" -ge 2 ] && break
  else
    PASS_STREAK=0
  fi
done
XPC_MB="0"
for helper in PestoImageDecoder PestoMediaHelper; do
  for hpid in $(pgrep -x "$helper" 2>/dev/null || true); do
    HLINE="$(footprint "$hpid" 2>/dev/null | grep -m1 -E 'Footprint:' || true)"
    if [ -n "$HLINE" ]; then
      HMB="$(echo "$HLINE" | sed -nE 's/.*Footprint: *([0-9.]+) *([KMG]?B).*/\1 \2/p' | awk '{ if ($2=="B") print $1/1048576; else if ($2=="KB") print $1/1024; else if ($2=="GB") print $1*1024; else if ($2=="MB") print $1 }')"
      if [ -n "$HMB" ]; then
        XPC_MB=$(awk -v a="$XPC_MB" -v b="$HMB" 'BEGIN { printf "%.1f", a + b }')
        echo "xpc-helper: ${helper} (pid ${hpid}) ${HMB} MB"
      fi
    fi
  done
done
TOTAL_MB=$(awk -v a="${MB:-0}" -v b="$XPC_MB" 'BEGIN { printf "%.1f", a + b }')

[ -n "$MB" ] || { echo "check-memory-budget: footprint printed nothing for pid $PID" >&2; exit 1; }
if [ "$SHELF" != closed ]; then
  command_file checkShelfVisibility
  for _ in $(seq 1 20); do
    grep -Fxq "shelf is on screen" "$WORK/commands.log" 2>/dev/null && break
    sleep 1
  done
  grep -Fxq "shelf is on screen" "$WORK/commands.log" || {
    echo "check-memory-budget: the shelf was not visible when footprint was measured" >&2
    exit 1
  }
fi
echo "memory: ${MB} MB footprint on the ${SEED} history, shelf ${SHELF} (budget ${BUDGET_MB} MB; peak ${PEAK_MB} MB, xpc ${XPC_MB} MB, total ${TOTAL_MB} MB)"
awk -v mb="$MB" -v budget="$BUDGET_MB" 'BEGIN { exit (mb + 0 < budget + 0) ? 0 : 1 }' \
  || { echo "check-memory-budget: over the budget" >&2; exit 1; }
