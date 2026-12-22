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
cd "$(dirname "$0")/.."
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

enqueue() { # <work dir> <command>
  printf '%s' "$2" > "$1/commands/$(printf '%020d' "$(python3 -c 'import time;print(time.monotonic_ns())')")-$(uuidgen).cmd"
}

FAILED=0
for seed in ${SEEDS:-imported mixed large}; do
  W="$OUT/pesto-work-$LABEL-$seed"
  mkdir -p "$W/commands"
  PESTO_UITEST_SESSION="shelf-$LABEL-$seed" PESTO_UITEST_DIR="$W" PESTO_UITEST_SEED="$seed" \
    PESTO_UITEST_ACCESSIBILITY=trusted PESTO_UITEST_DEFAULT_hasOnboarded=true \
    PESTO_UITEST_DEFAULT_linkPreviewsEnabled=true PESTO_UITEST_LINK_STUB_MS="${LINK_STUB_MS:-250}" \
    PESTO_UITEST_PERF_TIMELINE=1 "$APP/Contents/MacOS/Pesto" -UITestMode > "$OUT/$seed.app.log" 2>&1 &
  PID=$!
  trap 'kill $PID 2>/dev/null || true' EXIT
  for _ in $(seq 1 900); do [ -f "$W/ready.json" ] && break; sleep 1; done
  [ -f "$W/ready.json" ] || { echo "== $seed: the app never became ready" >&2; FAILED=1; kill $PID 2>/dev/null || true; continue; }
  enqueue "$W" showOverlay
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
    rm -f "$W/bench-done"
    START=$(wc -l < "$W/perf-timeline.tsv" 2>/dev/null || echo 0)
    TRACE=""
    if [ -n "${PROFILE:-}" ] && [ "$drive" = "${PROFILE_DRIVE:-benchCycleCollections}" ]; then
      TRACE="$OUT/$LABEL-$seed-$drive.trace"
      xcrun xctrace record --template 'Time Profiler' --attach "$PID" --time-limit "${PROFILE_SECONDS:-30}s" \
        --output "$TRACE" --no-prompt < /dev/null > "$OUT/$seed-$drive.xctrace.log" 2>&1 &
      TRACE_PID=$!
      sleep 5
    fi
    enqueue "$W" "$drive"
    for _ in $(seq 1 120); do [ -f "$W/bench-done" ] && break; sleep 1; done
    [ -f "$W/bench-done" ] || { echo "== $seed/$drive: did not finish in 120 s" >&2; FAILED=1; continue; }
    sleep 1
    if [ -n "$TRACE" ]; then
      wait "$TRACE_PID" || true
      xcrun xctrace export --input "$TRACE" --xpath '/trace-toc/run/data/table[@schema="time-profile"]' \
        < /dev/null > "$OUT/$LABEL-$seed-$drive.tp.xml" 2>/dev/null || true
      echo "-- main-thread profile of $drive"
      python3 "$HERE/profile-scroll/top_frames.py" "$OUT/$LABEL-$seed-$drive.tp.xml" --top "${PROFILE_TOP:-30}" || true
    fi
    tail -n +"$((START + 1))" "$W/perf-timeline.tsv" > "$OUT/$LABEL-$seed-$drive.tsv"
    echo "== $LABEL / $seed / $drive"
    if ! python3 "$HERE/profile-scroll/shelf_report.py" "$OUT/$LABEL-$seed-$drive.tsv" --json "$OUT/$LABEL-$seed-$drive.json"; then
      if [ "${BENCH_RETRIES:-1}" -gt 0 ]; then
        echo "== $LABEL / $seed / $drive: retrying once after transient jitter"
        rm -f "$W/bench-done"
        START=$(wc -l < "$W/perf-timeline.tsv" 2>/dev/null || echo 0)
        enqueue "$W" "$drive"
        for _ in $(seq 1 120); do [ -f "$W/bench-done" ] && break; sleep 1; done
        sleep 1
        tail -n +"$((START + 1))" "$W/perf-timeline.tsv" > "$OUT/$LABEL-$seed-$drive.tsv"
        python3 "$HERE/profile-scroll/shelf_report.py" "$OUT/$LABEL-$seed-$drive.tsv" --json "$OUT/$LABEL-$seed-$drive.json"
      else
        false
      fi
    fi
  done
  kill $PID 2>/dev/null || true
  wait $PID 2>/dev/null || true
  rm -rf "$W"
done
# The `imported` history is judged against its budgets (render counts tightly, times by a multiple); RECORD=1 also appends the run
# to docs/perf/history/shelf.jsonl, with the machine, so a number can be followed over time (`perf_history.py trend`).
shopt -s nullglob
JSONS=("$OUT"/*.json)
if [ ${#JSONS[@]} -gt 0 ]; then
  python3 "$HERE/profile-scroll/check-shelf-budget.py" "${JSONS[@]}" || FAILED=1
  [ -n "${RECORD:-}" ] && python3 "$HERE/profile-scroll/perf_history.py" record "${JSONS[@]}" --note "${NOTE:-$LABEL}"
fi
echo "logs: $OUT"
exit $FAILED
