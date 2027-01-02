#!/bin/bash
# SPDX-License-Identifier: MIT
# Records an Animation Hitches trace of the shelf while a trackpad-like scroll runs, and prints the hitch summary.
# Needs the Mac unlocked and awake (a locked screen draws nothing), Accessibility for the terminal (the scroll is posted
# as real events), and a signed Profile app (`-configuration Profile`: Release with test hooks, which a Release build ignores) with the embedded test bundles removed (see `make install` for the steps).
#
#   scripts/profile-scroll.sh <label> <path/to/Pesto.app> [seed]     # seed defaults to "large"; try "marketing"
set -euo pipefail
source "$(dirname "$0")/lib-lock.sh"
take_locks heavy screen -- "$@"
LABEL=${1:?label}; APP=${2:?app path}; SEED=${3:-large}
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
HERE="$(cd "$(dirname "$0")" && pwd)"
source "$HERE/uitest-command.sh"
OUT="${PROFILE_OUT:-$(mktemp -d)}"
W="$OUT/pesto-work-$LABEL"            # the app only accepts a work directory whose name starts with "pesto-"
mkdir -p "$W/commands"
swiftc -O "$HERE/profile-scroll/scroll.swift" -o "$OUT/scroll"

APP_ENV=(
  "PESTO_UITEST_SESSION=prof-$LABEL"
  "PESTO_UITEST_DIR=$W"
  "PESTO_UITEST_SEED=$SEED"
  "PESTO_UITEST_ACCESSIBILITY=trusted"
  "PESTO_UITEST_DEFAULT_hasOnboarded=true"
  "PESTO_UITEST_DEFAULT_linkPreviewsEnabled=${LINK_PREVIEWS:-false}"
  "PESTO_UITEST_PERF_TIMELINE=1"
)
if [[ -n "${APPEARANCE:-}" ]]; then
  APP_ENV+=("PESTO_UITEST_DEFAULT_appearanceMode=$APPEARANCE")
fi
if [[ -n "${SHELF_SURFACE:-}" ]]; then
  APP_ENV+=("PESTO_UITEST_DEFAULT_shelfSurface=$SHELF_SURFACE")
fi
if [[ "${LINK_PREVIEWS:-false}" == "true" ]]; then
  APP_ENV+=("PESTO_UITEST_LINK_STUB_MS=${LINK_STUB_MS:-250}")
fi
env "${APP_ENV[@]}" "$APP/Contents/MacOS/Pesto" -UITestMode > "$OUT/$LABEL.app.log" 2>&1 &
PID=$!
TRACE=""
KTRACE_BEFORE="$OUT/ktrace-before-$LABEL.txt"
snapshot_ktraces() {
  local tmp_root="${TMPDIR:-/tmp}"
  tmp_root="${tmp_root%/}"
  : > "$KTRACE_BEFORE"
  for kt in "$tmp_root"/instruments*.ktrace; do
    if [[ -e "$kt" ]]; then
      printf '%s\n' "$kt" >> "$KTRACE_BEFORE"
    fi
  done
}
cleanup_new_ktraces() {
  [[ "${KEEP_TRACE:-0}" == "1" ]] && { rm -f "$KTRACE_BEFORE"; return 0; }
  [[ -f "$KTRACE_BEFORE" ]] || return 0
  local tmp_root="${TMPDIR:-/tmp}"
  tmp_root="${tmp_root%/}"
  for kt in "$tmp_root"/instruments*.ktrace; do
    [[ -e "$kt" ]] || continue
    grep -Fxq -- "$kt" "$KTRACE_BEFORE" 2>/dev/null || rm -rf -- "$kt" 2>/dev/null || true
  done
  rm -f "$KTRACE_BEFORE"
}
cleanup() {
  if [[ -n "$TRACE" ]]; then
    local rec
    rec=$(pgrep -P "$TRACE" -x xctrace || true)
    [[ -n "$rec" ]] && kill -INT "$rec" 2>/dev/null || true
    kill -TERM "$TRACE" 2>/dev/null || true
    wait "$TRACE" 2>/dev/null || true
    TRACE=""
  fi
  kill "$PID" 2>/dev/null || true
  wait "$PID" 2>/dev/null || true
  rm -rf "$W"
  cleanup_new_ktraces
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
for _ in $(seq 1 900); do [ -f "$W/ready.json" ] && break; sleep 1; done
[ -f "$W/ready.json" ] || { echo "the app never became ready" >&2; exit 1; }
uitest_command "$W" showOverlay
sleep 6
# The recording is stopped (Ctrl-C) a second after the scroll ends, not by a time limit: finishing a trace takes
# longer the longer it ran (a 40 s limit took 87 s to finish on the 5,000-text history, past the old deadline, and one
# such run never finished at all; docs/perf/shelf-2026-11.md, 2026-12-02). The deadline still stops a stuck run.
DEADLINE=${PROFILE_RECORD_DEADLINE:-180}
snapshot_ktraces
"$HERE/run-with-deadline.sh" "$DEADLINE" xcrun xctrace record --template 'Animation Hitches' --attach "$PID" \
  --output "$OUT/$LABEL.trace" --no-prompt < /dev/null > "$OUT/$LABEL.xctrace.log" 2>&1 &
TRACE=$!
sleep 6
if [[ "${SCROLL_MODE:-standard}" == "deep" ]]; then
  "$OUT/scroll" "${SCROLL_SWEEPS:-24}" --deep > "$OUT/$LABEL.input"
elif [[ "${SCROLL_MODE:-standard}" == "sustained" ]]; then
  "$OUT/scroll" "${SCROLL_SWEEPS:-40}" --sustained > "$OUT/$LABEL.input"
else
  "$OUT/scroll" "${SCROLL_SWEEPS:-6}" > "$OUT/$LABEL.input"
fi
sleep 1
RECORDER=$(pgrep -P "$TRACE" -x xctrace || true)
if [ -n "$RECORDER" ]; then
  kill -INT "$RECORDER" 2>/dev/null || true
else
  echo "profile-scroll: found no xctrace to stop; the recording runs until the $DEADLINE s deadline" >&2
fi
TRACE_STATUS=0
wait "$TRACE" || TRACE_STATUS=$?
TRACE=""
[ "$TRACE_STATUS" -eq 0 ] || {
  echo "profile-scroll: xctrace record failed (status $TRACE_STATUS, 124 means it hung past $DEADLINE s): $OUT/$LABEL.xctrace.log" >&2
  exit 4
}
# Hitches are counted only while frames are produced, so a shelf that never moved would read as a pass: the run fails
# unless the app reported the shelf's scroll offset travelling at least 300 points (P-06).
TRAVEL=$(python3 - "$W/perf-timeline.tsv" <<'PY'
import re, sys
try:
    offsets = [int(m.group(1)) for line in open(sys.argv[1]) if (m := re.search(r"shelfScroll\((-?\d+)\)", line))]
except OSError:
    offsets = []
print(max(offsets) - min(offsets) if offsets else 0)
PY
)
echo "shelf scroll travel: $TRAVEL points"
[ "$TRAVEL" -ge 300 ] || { echo "profile-scroll: the shelf did not scroll (travel $TRAVEL points): the hitch numbers prove nothing" >&2; exit 3; }
for table in hitches hitches-frame-lifetimes; do
  "$HERE/run-with-deadline.sh" 180 xcrun xctrace export --input "$OUT/$LABEL.trace" \
    --xpath "/trace-toc/run/data/table[@schema=\"$table\"]" < /dev/null > "$OUT/$LABEL-$table.xml" || {
    echo "profile-scroll: exporting $table failed or hung (status $?)" >&2
    exit 5
  }
done
echo "== $LABEL ($SEED)"
python3 "$HERE/profile-scroll/hitches.py" "$OUT/$LABEL"
if [[ "${KEEP_TRACE:-0}" != "1" ]]; then
  rm -rf "$OUT/$LABEL.trace"
fi
echo "trace and logs: $OUT"
