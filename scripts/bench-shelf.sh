#!/bin/bash
# SPDX-License-Identifier: MIT
# Measures what one arrow press, a held arrow and a collection switch cost the shelf, on histories shaped like real ones
# (`imported`: what a Paste import leaves; `mixed`; `large`). The app drives itself through the same code a key press
# runs (UI-test commands `benchArrowSteps`, `benchArrowHold`, `benchCycleCollections`), so no Accessibility grant and no
# synthetic key events are needed, but the Mac must be unlocked and awake: a locked screen draws no frames. Link previews
# stay ON and are answered by a local stub after a fixed wait (`PESTO_UITEST_LINK_STUB_MS`), so no request leaves the Mac.
#
#   scripts/bench-shelf.sh [label]            # SEEDS="imported mixed" to choose histories, DRIVES="benchCycleCollections" to
#                                             # choose drives, RECORD=1 to append the run to docs/perf/history/shelf.jsonl
#
# PROFILE=1 also records a Time Profiler trace of one drive (PROFILE_DRIVE, default benchCycleCollections) and prints
# where the main thread spent its time (`profile-scroll/top_frames.py`).
#
# Prints, per history and drive: commit time per step (p50, p95, max) and how many view bodies ran per step.
set -euo pipefail
source "$(dirname "$0")/lib-lock.sh"
take_locks heavy screen -- "$@"
cd "$(dirname "$0")/.."
source scripts/uitest-command.sh
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
LABEL=${1:-$(git rev-parse --abbrev-ref HEAD | tr '/' '-')}
IDENTITY="Pesto Development"
OUT=$(mktemp -d)
HERE="$(cd "$(dirname "$0")" && pwd)"

if pgrep -x Pesto > /dev/null; then echo "bench-shelf: a Pesto is running; quit it first (two at once spoil each other)" >&2; exit 1; fi

if [[ "${PESTO_SKIP_PROFILE_BUILD:-0}" != "1" ]]; then
  make generate > /dev/null
  xcodebuild -project Pesto.xcodeproj -scheme Pesto -configuration Profile -destination 'platform=macOS' \
    -derivedDataPath .build/xcode-profile CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build > "$OUT/build.log" 2>&1
fi
APP="$OUT/Pesto.app"
ditto .build/xcode-profile/Build/Products/Profile/Pesto.app "$APP"
rm -rf "$APP"/Contents/PlugIns/*.xctest "$APP"/Contents/PlugIns/*.xctest.dSYM
codesign -f -s "$IDENTITY" "$APP/Contents/Frameworks/PestoCore.framework" > /dev/null 2>&1
codesign -f -s "$IDENTITY" --entitlements Sources/MediaHelper/PestoMediaHelper.entitlements \
  "$APP/Contents/XPCServices/PestoMediaHelper.xpc" > /dev/null 2>&1
codesign -f -s "$IDENTITY" --entitlements Sources/ImageDecoder/PestoImageDecoder.entitlements \
  "$APP/Contents/XPCServices/PestoImageDecoder.xpc" > /dev/null 2>&1
codesign -f -s "$IDENTITY" --entitlements Sources/Controls/PestoControls.entitlements \
  "$APP/Contents/PlugIns/PestoControls.appex" > /dev/null 2>&1
codesign -f -s "$IDENTITY" --entitlements Sources/Resources/Pesto.entitlements "$APP" > /dev/null 2>&1

FAILED=0
PID=""
W=""
TRACE=""
TRACE_PID=""
KTRACE_BEFORE=""
snapshot_ktraces() {
  local tmp_root="${TMPDIR:-/tmp}"
  tmp_root="${tmp_root%/}"
  KTRACE_BEFORE="$OUT/ktrace-before-$1.txt"
  : > "$KTRACE_BEFORE"
  for kt in "$tmp_root"/instruments*.ktrace; do
    if [[ -e "$kt" ]]; then
      printf '%s\n' "$kt" >> "$KTRACE_BEFORE"
    fi
  done
}
cleanup_new_ktraces() {
  [[ -n "${KTRACE_BEFORE:-}" ]] || return 0
  if [[ "${KEEP_TRACE:-0}" == "1" ]]; then
    rm -f "$KTRACE_BEFORE"
    KTRACE_BEFORE=""
    return 0
  fi
  if [[ -f "$KTRACE_BEFORE" ]]; then
    local tmp_root="${TMPDIR:-/tmp}"
    tmp_root="${tmp_root%/}"
    for kt in "$tmp_root"/instruments*.ktrace; do
      [[ -e "$kt" ]] || continue
      grep -Fxq -- "$kt" "$KTRACE_BEFORE" 2>/dev/null || rm -rf -- "$kt" 2>/dev/null || true
    done
    rm -f "$KTRACE_BEFORE"
  fi
  KTRACE_BEFORE=""
}
cleanup() {
  if [[ -n "${TRACE_PID:-}" ]]; then
    kill -INT "$TRACE_PID" 2>/dev/null || true
    for _ in $(seq 1 10); do
      kill -0 "$TRACE_PID" 2>/dev/null || break
      sleep 0.5
    done
    kill -TERM "$TRACE_PID" 2>/dev/null || true
    wait "$TRACE_PID" 2>/dev/null || true
    TRACE_PID=""
  fi
  if [[ -n "${TRACE:-}" && "${KEEP_TRACE:-0}" != "1" ]]; then
    rm -rf "$TRACE"
    TRACE=""
  fi
  cleanup_new_ktraces
  if [[ -n "${PID:-}" ]]; then
    kill "$PID" 2>/dev/null || true
    wait "$PID" 2>/dev/null || true
    PID=""
  fi
  [[ -n "${W:-}" ]] && rm -rf "$W"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

for seed in ${SEEDS:-imported mixed large}; do
  W="$OUT/pesto-work-$LABEL-$seed"
  mkdir -p "$W/commands"
  SHELF_ENV=(
    "PESTO_UITEST_SESSION=shelf-$LABEL-$seed"
    "PESTO_UITEST_DIR=$W"
    "PESTO_UITEST_SEED=$seed"
    "PESTO_UITEST_ACCESSIBILITY=trusted"
    "PESTO_UITEST_DEFAULT_hasOnboarded=true"
    "PESTO_UITEST_DEFAULT_linkPreviewsEnabled=true"
    "PESTO_UITEST_LINK_STUB_MS=${LINK_STUB_MS:-250}"
    "PESTO_UITEST_PERF_TIMELINE=1"
  )
  if [[ -n "${APPEARANCE:-}" ]]; then
    SHELF_ENV+=("PESTO_UITEST_DEFAULT_appearanceMode=$APPEARANCE")
  fi
  env "${SHELF_ENV[@]}" "$APP/Contents/MacOS/Pesto" -UITestMode > "$OUT/$seed.app.log" 2>&1 &
  PID=$!
  TRACE_PID=""
  for _ in $(seq 1 900); do [ -f "$W/ready.json" ] && break; sleep 1; done
  [ -f "$W/ready.json" ] || { echo "== $seed: the app never became ready" >&2; FAILED=1; kill "$PID" 2>/dev/null || true; wait "$PID" 2>/dev/null || true; PID=""; rm -rf "$W"; continue; }
  uitest_command "$W" showOverlay
  sleep 8
  PREV_LINES=$(wc -l < "$W/perf-timeline.tsv" 2>/dev/null || echo 0)
  QUIET_STREAK=0
  for _ in $(seq 1 15); do
    sleep 1
    CURR_LINES=$(wc -l < "$W/perf-timeline.tsv" 2>/dev/null || echo 0)
    if [ "$CURR_LINES" -eq "$PREV_LINES" ]; then
      QUIET_STREAK=$((QUIET_STREAK + 1))
      [ "$QUIET_STREAK" -ge 2 ] && break
    else
      QUIET_STREAK=0
    fi
    PREV_LINES=$CURR_LINES
  done
  for drive in ${DRIVES:-benchArrowSteps benchArrowHold benchCycleCollections benchCycleHold}; do
    MAX_ATTEMPTS=$((${BENCH_RETRIES:-2} + 1))
    ATTEMPT=1
    while true; do
      rm -f "$W/bench-done"
      START=$(wc -l < "$W/perf-timeline.tsv" 2>/dev/null || echo 0)
      TRACE=""
      if [ -n "${PROFILE:-}" ] && [ "$drive" = "${PROFILE_DRIVE:-benchCycleCollections}" ] && [ "$ATTEMPT" -eq 1 ]; then
        TRACE="$OUT/$LABEL-$seed-$drive.trace"
        snapshot_ktraces "$seed-$drive"
        xcrun xctrace record --template 'Time Profiler' --attach "$PID" --time-limit "${PROFILE_SECONDS:-30}s" \
          --output "$TRACE" --no-prompt < /dev/null > "$OUT/$seed-$drive.xctrace.log" 2>&1 &
        TRACE_PID=$!
        sleep 5
      fi
      uitest_command "$W" "$drive"
      for _ in $(seq 1 120); do [ -f "$W/bench-done" ] && break; sleep 1; done
      if [ ! -f "$W/bench-done" ]; then
        echo "== $seed/$drive: did not finish in 120 s" >&2
        # "received" in this log tells a command the app never read from a shelf that stopped.
        echo "-- commands the app read:" >&2
        tail -5 "$W/commands.log" >&2 || true
        if [ -n "${TRACE_PID:-}" ]; then
          kill -INT "$TRACE_PID" 2>/dev/null || true
          wait "$TRACE_PID" 2>/dev/null || true
          TRACE_PID=""
        fi
        if [[ -n "$TRACE" && "${KEEP_TRACE:-0}" != "1" ]]; then
          rm -rf "$TRACE"
        fi
        TRACE=""
        cleanup_new_ktraces
        FAILED=1
        break
      fi
      sleep 1
      if [ -n "$TRACE" ]; then
        wait "$TRACE_PID" || true
        TRACE_PID=""
        xcrun xctrace export --input "$TRACE" --xpath '/trace-toc/run/data/table[@schema="time-profile"]' \
          < /dev/null > "$OUT/$LABEL-$seed-$drive.tp.xml" 2>/dev/null || true
        echo "-- main-thread profile of $drive"
        python3 "$HERE/profile-scroll/top_frames.py" "$OUT/$LABEL-$seed-$drive.tp.xml" --top "${PROFILE_TOP:-30}" || true
        if [[ "${KEEP_TRACE:-0}" != "1" ]]; then
          rm -rf "$TRACE"
        fi
        TRACE=""
        cleanup_new_ktraces
      fi
      tail -n +"$((START + 1))" "$W/perf-timeline.tsv" > "$OUT/$LABEL-$seed-$drive.tsv"
      echo "== $LABEL / $seed / $drive (attempt $ATTEMPT/$MAX_ATTEMPTS)"
      BUDGET_RC=0
      if python3 "$HERE/profile-scroll/shelf_report.py" "$OUT/$LABEL-$seed-$drive.tsv" --json "$OUT/$LABEL-$seed-$drive.json"; then
        python3 "$HERE/profile-scroll/check-shelf-budget.py" "$OUT/$LABEL-$seed-$drive.json" || BUDGET_RC=$?
      else
        BUDGET_RC=2
      fi
      if [ "$BUDGET_RC" -eq 0 ]; then
        break
      elif [ "$BUDGET_RC" -eq 2 ] && [ "$ATTEMPT" -lt "$MAX_ATTEMPTS" ]; then
        echo "== $LABEL / $seed / $drive: timing jitter detected; retrying ($((ATTEMPT + 1))/$MAX_ATTEMPTS)"
        ATTEMPT=$((ATTEMPT + 1))
        sleep 2
        continue
      else
        FAILED=1
        break
      fi
    done
  done
  kill $PID 2>/dev/null || true
  wait $PID 2>/dev/null || true
  rm -rf "$W"
done
# The `imported` history is judged per drive above (retrying timing jitter exit 2, failing fast on render regression
# exit 1); RECORD=1 appends the run to docs/perf/history/shelf.jsonl (`perf_history.py trend`).
shopt -s nullglob
JSONS=("$OUT"/*.json)
if [ ${#JSONS[@]} -gt 0 ]; then
  [ -n "${RECORD:-}" ] && python3 "$HERE/profile-scroll/perf_history.py" record "${JSONS[@]}" --note "${NOTE:-$LABEL}"
fi
echo "logs: $OUT"
exit $FAILED
