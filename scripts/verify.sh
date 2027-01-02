#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Pesto verification gate: lint, Core tests, Debug build, hosted tests, UI tests + screenshots, and the iPhone and iPad
# app's tests on their simulators.
# Prints a pass/fail summary and exits non-zero if any step fails.
#
#   scripts/verify.sh           everything (UI tests take a few minutes and drive real windows)
#   scripts/verify.sh --local-only  what CI cannot run: build, memory budgets, shelf bench, Mac UI/snapshots, and iOS/iPadOS simulators
#   scripts/verify.sh --fast    lint + Core tests + build only (no Release build, no hosted or UI tests)
#   scripts/verify.sh --no-ui   everything except the UI tests (what CI runs; hosted PestoTests still run)
#   scripts/verify.sh --scoped  changeset-scoped dev/PR run (lint + targeted Core/hosted/iOS tests from git diff)
#   scripts/verify.sh --since-pass
#                               the whole gate, minus the steps that nothing changed since the last whole pass can
#                               reach (scripts/verify_delta.py). lint, both builds and the Core tests always run.
#   scripts/verify.sh --stage=core|app|mobile
#                               one part of the gate, combinable with --no-ui (what each CI job runs, so a part
#                               re-runs alone): core = lint + Core tests, app = Debug build, Release build check
#                               and the hosted tests, mobile = the iPhone and iPad app's tests. The three stages are
#                               the whole gate; with no --stage nothing changes.
#
# Screenshots of the app's own windows land in .build/ui-screenshots/<run>/<Test>/<step>.png.
# One-time machine setup for the UI tests: docs/testing.md.

set -uo pipefail
[[ -n "${VERIFY_PRINT_PLAN:-}" ]] || source "$(dirname "$0")/lib-lock.sh"
ARGUMENTS=("$@")
cd "$(dirname "$0")/.."

# A sleeping display hangs the UI tests, so the whole run holds the Mac awake.
if [[ -z "${VERIFY_CAFFEINATED:-}" ]] && command -v caffeinate >/dev/null; then
  exec env VERIFY_CAFFEINATED=1 caffeinate -dis "$0" "$@"
fi

FAST=0
SKIP_UI=0
SCOPED=0
LOCAL_ONLY=0
FAIL_FAST=1
VERBOSE="${VERIFY_VERBOSE:-0}"
RESUME_DIR=""
SINCE_PASS=0
CARRIED_BASE=""
CARRIED_STEPS=""
RESULTS_FROM=""
STAGE=""
while [[ $# -gt 0 ]]; do
  argument="$1"
  case "$argument" in
    --fast) FAST=1 ;;
    --no-ui) SKIP_UI=1 ;;
    --scoped) SCOPED=1 ;;
    --since-pass) SINCE_PASS=1 ;;
    --local-only) LOCAL_ONLY=1 ;;
    --keep-going) FAIL_FAST=0 ;;
    --fail-fast) FAIL_FAST=1 ;;
    --verbose) VERBOSE=1 ;;
    --resume=*) RESUME_DIR="${argument#--resume=}" ;;
    --resume)
      if [[ $# -gt 1 && "${2:-}" != --* ]]; then
        RESUME_DIR="$2"; shift
      else
        RESUME_DIR="__LATEST__"
      fi
      ;;
    --stage=core|--stage=app|--stage=mobile) STAGE="${argument#--stage=}" ;;
    # Any other spelling (`--stage`, `--stage core`, `--stage=`) would otherwise plan the whole gate.
    --stage*)
      echo "verify.sh: --stage takes core, app or mobile, as --stage=core" >&2
      exit 2
      ;;
    *) ;;
  esac
  shift
done
if [[ -n "$STAGE" && ($FAST -eq 1 || $SCOPED -eq 1 || $LOCAL_ONLY -eq 1) ]]; then
  echo "verify.sh: --stage cannot be combined with --fast, --scoped or --local-only" >&2
  exit 2
fi
if [[ $LOCAL_ONLY -eq 1 && ($FAST -eq 1 || $SKIP_UI -eq 1 || $SCOPED -eq 1) ]]; then
  echo "verify.sh: --local-only cannot be combined with --fast, --no-ui or --scoped" >&2
  exit 2
fi
if [[ -n "$RESUME_DIR" && ($FAST -eq 1 || $SCOPED -eq 1 || -n "$STAGE") ]]; then
  echo "verify.sh: --resume cannot be combined with --fast, --scoped or --stage" >&2
  exit 2
fi
if [[ $SINCE_PASS -eq 1 && ($FAST -eq 1 || $SKIP_UI -eq 1 || $SCOPED -eq 1 || $LOCAL_ONLY -eq 1 || -n "$RESUME_DIR" || -n "$STAGE") ]]; then
  echo "verify.sh: --since-pass runs the whole gate and cannot be combined with a flag that runs part of it" >&2
  exit 2
fi

# The Core tests, lint and a build share the Mac; the rest needs its desktop, or at least its full speed.
gate_locks() {
  if [[ $SCOPED -eq 1 ]]; then
    python3 scripts/verify_scope.py | python3 -c 'import json,sys
plan = json.load(sys.stdin)
print("heavy screen" if plan.get("run_hosted") or plan.get("run_ui") else "heavy" if plan.get("run_mobile") else "")' || echo "heavy screen"
    return
  fi
  [[ $FAST -eq 1 || "$STAGE" == core ]] && return
  [[ "$STAGE" == mobile ]] && echo "heavy" || echo "heavy screen"
}
if [[ -z "${VERIFY_PRINT_PLAN:-}" ]]; then
  LOCKS="$(gate_locks)"
  # shellcheck disable=SC2086
  [[ -z "$LOCKS" ]] || take_locks $LOCKS -- ${ARGUMENTS[@]+"${ARGUMENTS[@]}"}
fi

if [[ $SINCE_PASS -eq 1 ]]; then
  if [[ -n "$(git status --porcelain 2>/dev/null)" ]]; then
    echo "verify.sh: --since-pass requires a clean working tree, new files included" >&2
    exit 2
  fi
  CARRIED_BASE="$(python3 scripts/verify_delta.py find-base)" || exit 2
  # A carried receipt written here would replace the note of the very gate it cites.
  if [[ "$(git rev-parse "$CARRIED_BASE^{tree}")" == "$(git rev-parse 'HEAD^{tree}')" ]]; then
    echo "verify.sh: the whole gate already passed on these files (${CARRIED_BASE:0:12}); nothing to run"
    exit 0
  fi
  delta_plan="$(python3 scripts/verify_delta.py plan --base "$CARRIED_BASE")" || exit 2
  CARRIED_STEPS="$(python3 -c 'import json,sys; print(" ".join(json.loads(sys.argv[1])["carried"]))' "$delta_plan")" || exit 2
  echo "since the whole gate on ${CARRIED_BASE:0:12}: carrying over ${CARRIED_STEPS:-nothing}"
  python3 -c 'import json,sys; [print(f"  runs {step}: {path}") for step, path in json.loads(sys.argv[1])["causes"].items()]' "$delta_plan"
fi
RUNS_SNAPSHOTS=0

# The steps of the gate, in the order they run, and the stage each belongs to.
stage_of() {
  case "$1" in
    lint | core) echo core ;;
    mobile) echo mobile ;;
    *) echo app ;;
  esac
}

plan_steps() {
  if [[ $LOCAL_ONLY -eq 1 ]]; then
    echo "build memory memory_pictures shelf_bench first_open hosted mobile"
    return
  fi
  local steps="lint build"
  [[ $FAST -eq 0 ]] && steps+=" release"
  steps+=" core"
  if [[ $FAST -eq 0 ]]; then
    [[ $SKIP_UI -eq 0 ]] && steps+=" memory memory_pictures shelf_bench first_open"
    steps+=" hosted mobile"
  fi
  [[ -z "$STAGE" ]] && { echo "$steps"; return; }
  local step chosen=""
  for step in $steps; do
    [[ "$(stage_of "$step")" == "$STAGE" ]] && chosen+="${chosen:+ }$step"
  done
  echo "$chosen"
}

PLAN="$(plan_steps)"
if [[ -n "${VERIFY_PRINT_PLAN:-}" ]]; then
  echo "$PLAN"
  exit 0
fi
wants() { [[ " $PLAN " == *" $1 "* ]]; }
carried_over() { [[ " $CARRIED_STEPS " == *" $1 "* ]]; }

RESUME_PASSED_FILE=""
if [[ -n "$RESUME_DIR" ]]; then
  if [[ "$RESUME_DIR" == "__LATEST__" ]]; then
    RESUME_DIR="$(ls -td .build/verify/*/ 2>/dev/null | head -1 || true)"
  fi
  RESUME_DIR="${RESUME_DIR%/}"
  if [[ -z "$RESUME_DIR" || ! -f "$RESUME_DIR/run-meta.json" ]]; then
    echo "verify.sh: --resume requires a run directory with run-meta.json (got '${RESUME_DIR:-none}')" >&2
    exit 2
  fi
  if [[ -n "$(git status --porcelain -uno 2>/dev/null)" ]]; then
    echo "verify.sh: --resume requires a clean working tree" >&2
    exit 2
  fi
  CURRENT_TREE="$(git rev-parse 'HEAD^{tree}' 2>/dev/null || echo "")"
  RESUME_PASSED_FILE="$RESUME_DIR/resumed-passed.txt"
  if ! python3 - "$RESUME_DIR/run-meta.json" "$CURRENT_TREE" "$SKIP_UI" >"$RESUME_PASSED_FILE" <<'PY'
import json, sys
meta = json.load(open(sys.argv[1]))
current_tree, skip_ui = sys.argv[2], sys.argv[3] == "1"
if meta.get("dirty"):
    sys.stderr.write("verify.sh: cannot resume from a dirty run\n"); sys.exit(2)
if meta.get("tree") != current_tree:
    sys.stderr.write("verify.sh: HEAD^{tree} changed since %s; cannot resume\n" % sys.argv[1]); sys.exit(2)
if bool(meta.get("skip_ui")) != skip_ui:
    sys.stderr.write("verify.sh: --no-ui flag does not match the prior run\n"); sys.exit(2)
for step in meta.get("steps", []):
    if step.get("status") == "PASS":
        print(step.get("name", ""))
PY
  then
    rm -f "$RESUME_PASSED_FILE"
    exit 2
  fi
  # What the resumed run carried over or measured earlier stays said, or this receipt would pass for a whole, new gate.
  IFS=$'\t' read -r CARRIED_BASE CARRIED_STEPS RESULTS_FROM < <(python3 scripts/verify_delta.py origin --meta "$RESUME_DIR/run-meta.json") || true
  if [[ -z "$RESULTS_FROM" ]]; then
    echo "verify.sh: cannot read when '$RESUME_DIR' ran" >&2
    exit 2
  fi
  [[ "$CARRIED_BASE" == "-" ]] && CARRIED_BASE=""
  [[ "$CARRIED_STEPS" == "-" ]] && CARRIED_STEPS=""
fi

step_label_for_resume() {
  case "$1" in
    lint) echo "lint" ;;
    build) echo "build (Debug, warnings as errors)" ;;
    release) echo "release build (hardened runtime)" ;;
    core) echo "core tests" ;;
    memory) echo "memory budget" ;;
    memory_pictures) echo "memory budget, pictures" ;;
    shelf_bench) echo "shelf bench, imported" ;;
    first_open) echo "first open, imported" ;;
    hosted) [[ $SKIP_UI -eq 1 ]] && echo "hosted tests (UI skipped)" || echo "hosted + UI tests" ;;
    mobile) [[ $SKIP_UI -eq 1 ]] && echo "iOS unit tests (iPhone, iPad)" || echo "iOS unit + UI tests (iPhone, iPad)" ;;
    *) return 1 ;;
  esac
}

already_passed() {
  [[ -n "$RESUME_PASSED_FILE" && -f "$RESUME_PASSED_FILE" ]] || return 1
  local label
  label="$(step_label_for_resume "$1")" || return 1
  grep -qxF "$label" "$RESUME_PASSED_FILE"
}

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
# A running Pesto answers for the tests' windows and makes some of them skip, so the gate will not start next to one.
if [[ $FAST -eq 0 ]] && pgrep -x Pesto >/dev/null; then
  echo "verify.sh: Pesto is running. Quit it (menu bar icon > Quit Pesto) and run this again." >&2
  exit 2
fi

RUN="$(date +%Y%m%d-%H%M%S)"
LOGS=".build/verify/$RUN"
SHOTS=".build/ui-screenshots/$RUN"
DERIVED=".build/xcode"
mkdir -p "$LOGS"

NAMES=()
STATUS=()
DETAIL=()
SECONDS_TOTAL=$SECONDS

record() {
  if [[ -n "${RECORD_FILE:-}" ]]; then
    printf '%s\t%s\t%s\n' "$1" "$2" "$3" >> "$RECORD_FILE"
  else
    NAMES+=("$1"); STATUS+=("$2"); DETAIL+=("$3")
  fi
  printf '  %-4s  %-36s %s\n' "$2" "$1" "$((SECONDS - SECONDS_TOTAL)) s"
}

ingest_records() {
  local f name st detail
  for f in "$@"; do
    [[ -f "$f" ]] || continue
    while IFS=$'\t' read -r name st detail; do
      NAMES+=("$name"); STATUS+=("$st"); DETAIL+=("$detail")
    done < "$f"
  done
}

any_failed() {
  local st
  for st in "${STATUS[@]+"${STATUS[@]}"}"; do
    [[ "$st" == "FAIL" ]] && return 0
  done
  return 1
}

run_logged() {
  local logfile="$1"; shift
  if [[ "$VERBOSE" -eq 1 ]]; then
    "$@" 2>&1 | tee "$logfile" | { grep --line-buffered -E 'Test Case|Test Suite|Testing started|Executed [0-9]+ tests|✘|✔|FAILED:|error:' || true; }
    return "${PIPESTATUS[0]}"
  else
    "$@" >"$logfile" 2>&1
    return $?
  fi
}

# Run a command in its own process group and terminate the group if it stalls past `$1` seconds (default 45 min).
# Prevents a wedged CoreSimulator / xcodebuild launch from hanging overnight runs indefinitely.
run_with_timeout() {
  local seconds="$1"; shift
  python3 - "$seconds" "$@" <<'PY'
import os, signal, subprocess, sys

timeout = int(sys.argv[1])
cmd = sys.argv[2:]
# The job keeps the lock (scripts/lib-lock.sh) even if this script dies, so it gets the open descriptor too.
proc = subprocess.Popen(cmd, start_new_session=True, close_fds=False)

def forward(signum, _frame):
    try:
        os.killpg(proc.pid, signum)
    except ProcessLookupError:
        pass

signal.signal(signal.SIGTERM, forward)
signal.signal(signal.SIGINT, forward)

try:
    sys.exit(proc.wait(timeout=timeout))
except subprocess.TimeoutExpired:
    sys.stderr.write(f"xcodebuild: error: timed out after {timeout}s\n")
    sys.stderr.flush()
    try:
        os.killpg(proc.pid, signal.SIGTERM)
    except ProcessLookupError:
        pass
    try:
        proc.wait(timeout=10)
    except subprocess.TimeoutExpired:
        try:
            os.killpg(proc.pid, signal.SIGKILL)
        except ProcessLookupError:
            pass
        proc.wait()
    sys.exit(124)
PY
}

source scripts/shutdown-simulator.sh

step_lint() {
  if make lint >"$LOGS/lint.log" 2>&1; then
    record "lint" "PASS" "$(grep -E 'Found [0-9]+ violations' "$LOGS/lint.log" | tail -1 | sed 's/^Done linting! //')"
  else
    record "lint" "FAIL" "$(grep -E '(error|warning):' "$LOGS/lint.log" | head -3 | tr '\n' ' ')"
  fi
}

# Warnings in this repository's own Swift files. SWIFT_TREAT_WARNINGS_AS_ERRORS does not turn Swift 6's isolation
# diagnostics into errors (four of them built green until 2026-10-04), so the log is read instead.
project_warnings() {
  grep -E "^$PWD/(Sources|Tests)/[^:]+:[0-9]+:[0-9]+: warning:" "$1" | sed "s|$PWD/||" | sort -u
}

step_core() {
  printf '==> [%s] core tests\n' "$(date '+%H:%M:%S')"
  # On a hosted runner (3 cores) the parallel tests starve each other's timers; serial takes about a minute.
  # Keep PR CI fast by scaling SyncPerformanceTests to 200 clips (benchmarks.yml and local gates run 2,000).
  local core_clips=()
  [[ -n "${CI:-}" ]] && core_clips=(PESTO_SYNC_PERF_CLIPS="${PESTO_SYNC_PERF_CLIPS:-200}")
  run_logged "$LOGS/core.log" env ${core_clips[@]+"${core_clips[@]}"} swift test ${CI:+--no-parallel}
  local code=$?
  sed -i '' 's/\x1b\[[0-9;]*m//g' "$LOGS/core.log"
  local warnings
  warnings="$(project_warnings "$LOGS/core.log")"
  [[ -n "$warnings" ]] && record "core build warnings" "FAIL" "$(echo "$warnings" | wc -l | tr -d ' ') warnings: $(echo "$warnings" | head -3 | cut -c1-120 | tr '\n' ' ')"
  local judged judged_code
  judged="$(python3 scripts/verify_judge.py core "$LOGS/core.log")"
  judged_code=$?
  if [[ $code -ne 0 ]]; then
    sed 's/\x1b\[[0-9;]*m//g' "$LOGS/core.log" | grep -E '✘ Test .* recorded an issue|error:' | cut -c1-240 >>"$LOGS/failures.txt"
    record "core tests" "FAIL" "$(sed 's/\x1b\[[0-9;]*m//g' "$LOGS/core.log" | grep -E '✘|error:' | head -3 | tr '\n' ' ')"
  elif [[ $judged_code -ne 0 ]]; then
    record "core tests" "FAIL" "$(echo "$judged" | tr '\n' ' ')"
  else
    record "core tests" "PASS" "$judged"
  fi
}

step_build() {
  local warnings
  if make build >"$LOGS/build.log" 2>&1; then
    warnings="$(project_warnings "$LOGS/build.log")"
    if [[ -n "$warnings" ]]; then
      record "build (Debug, warnings as errors)" "FAIL" "$(echo "$warnings" | wc -l | tr -d ' ') warnings: $(echo "$warnings" | head -3 | cut -c1-120 | tr '\n' ' ')"
    else
      record "build (Debug, warnings as errors)" "PASS" ""
    fi
  else
    record "build (Debug, warnings as errors)" "FAIL" "$(grep -E '^/.*error:' "$LOGS/build.log" | sort -u | head -3 | tr '\n' ' ')"
  fi
}

step_release_build() {
  if [[ "${PESTO_SKIP_RELEASE_BUILD:-0}" == "1" ]]; then
    record "release build (hardened runtime)" "SKIP" "PESTO_SKIP_RELEASE_BUILD (pull request CI; the local gate builds it)"
    return
  fi
  if scripts/check-release-build.sh >"$LOGS/release.log" 2>&1; then
    record "release build (hardened runtime)" "PASS" "$(tail -1 "$LOGS/release.log" | cut -c1-90)"
  else
    record "release build (hardened runtime)" "FAIL" "$(grep -E 'error:|check-release-build' "$LOGS/release.log" | sort -u | head -3 | tr '\n' ' ')"
  fi
}

# The memory budget in AGENTS.md, measured on a Profile build (Release with test hooks) showing the shelf over the
# 5,000-clip history. Needs a window server, so it is skipped with --no-ui.
step_memory() {
  if scripts/check-memory-budget.sh >"$LOGS/memory.log" 2>&1; then
    record "memory budget" "PASS" "$(grep -m1 '^memory:' "$LOGS/memory.log" | cut -c1-110)"
  else
    record "memory budget" "FAIL" "$(grep -E '^memory:|check-memory-budget' "$LOGS/memory.log" | head -2 | tr '\n' ' ')"
  fi
}

# The same budget with 300 large pictures scrolled through to the end (P-06): the thumbnail cache is what grows.
step_memory_pictures() {
  if scripts/check-memory-budget.sh 150 pictures >"$LOGS/memory-pictures.log" 2>&1; then
    record "memory budget, pictures" "PASS" "$(grep -m1 '^memory:' "$LOGS/memory-pictures.log" | cut -c1-110)"
  else
    record "memory budget, pictures" "FAIL" "$(grep -E '^memory:|check-memory-budget' "$LOGS/memory-pictures.log" | head -2 | tr '\n' ' ')"
  fi
}

# The UI-test runner app is protected by macOS once it has been launched, so it cannot be overwritten by
# the next build. Setting the old bundle aside (a rename in an unprotected directory) works.
set_stale_runner_aside() {
  local runner="$DERIVED/Build/Products/Debug/PestoUITests-Runner.app"
  if [[ -e "$runner" ]]; then
    mkdir -p .build/stale-runners
    mv "$runner" ".build/stale-runners/PestoUITests-Runner-$RUN.app"
  fi
}

# Ad-hoc signing (`CODE_SIGN_IDENTITY=-`) changes Pesto.app's CDHash on every rebuild, which causes macOS TCC to block
# Pesto.app from reading/writing PestoUITests-Runner's sandboxed temp directory (`ready.json` never appears). Use the
# project's Apple Development identity locally when one is installed, and fall back to ad-hoc signing on CI or machines
# without a development certificate.
TEST_SIGN_ARGS=()
if [[ -n "${CI:-}" ]] || ! security find-identity -v -p codesigning 2>/dev/null | grep -q "Apple Development"; then
  TEST_SIGN_ARGS=(CODE_SIGN_IDENTITY=- CODE_SIGNING_ALLOWED=YES CODE_SIGNING_REQUIRED=YES CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM=)
fi

# A test that fails only because its host process died ("Test crashed with signal …") is re-run once, alone. If every
# failure of the run is such a crash and every one passes on its own, the gate passes and says which tests crashed;
# an assertion failure, or a second crash, is never forgiven. Prints the note and returns 0 when forgiven.
retry_host_crashes() {
  local summary="$1" failures
  failures="$(python3 scripts/verify_failures.py "$summary" 2>/dev/null)"
  [[ -n "$failures" ]] || return 1
  [[ -z "$(grep -v 'Test crashed with signal' <<<"$failures")" ]] || return 1
  local only=()
  while IFS= read -r argument; do only+=("$argument"); done < <(python3 scripts/verify_failures.py "$summary" --only-testing)
  [[ ${#only[@]} -gt 0 ]] || return 1
  local retry="$LOGS/crash-retry.xcresult"
  xcodebuild -project Pesto.xcodeproj -scheme Pesto -configuration Debug \
    -destination 'platform=macOS' -derivedDataPath "$DERIVED" \
    ${TEST_SIGN_ARGS[@]+"${TEST_SIGN_ARGS[@]}"} \
    "${only[@]}" -resultBundlePath "$retry" test >"$LOGS/crash-retry.log" 2>&1 || return 1
  echo "host crashed and passed on retry: $(sed 's/: Test crashed.*//' <<<"$failures" | tr '\n' ' ')(concurrent.log)"
}

# What an arrow press, a held arrow and a collection switch cost the shelf on a history shaped like a Paste import
# (docs/perf/shelf-2026-11.md): render counts tightly, times by a multiple of a developer Mac's. Needs an unlocked Mac.
step_shelf_bench() {
  if SEEDS=imported NOTE=verify scripts/bench-shelf.sh verify >"$LOGS/shelf-bench.log" 2>&1; then
    record "shelf bench, imported" "PASS" "$(grep -m1 'benchCycleCollections' "$LOGS/shelf-bench.log" | cut -c1-90)"
  else
    record "shelf bench, imported" "FAIL" "$(grep -E 'OVER|budget: FAILED|never became|did not finish' "$LOGS/shelf-bench.log" | head -3 | tr '\n' ' ')"
  fi
}

# The first shelf open of a launch, pre-warmed, over the imported-shaped history: the website's "under 100 ms to open" is this
# median (docs/perf/shelf-2026-11.md). Needs an unlocked Mac; three launches a side, about three minutes.
step_first_open() {
  if scripts/bench-first-open.sh 3 imported >"$LOGS/first-open.log" 2>&1; then
    record "first open, imported" "PASS" "$(grep -m1 '^== warm' "$LOGS/first-open.log" | cut -c1-90)"
  else
    record "first open, imported" "FAIL" "$(grep -E '^== warm|over [0-9]+ ms' "$LOGS/first-open.log" | head -2 | tr '\n' ' ')"
  fi
}

# The iPhone and iPad app on one simulator after the other (never two at once): unit tests, and the UI tests unless
# --no-ui. A UI test that belongs to one device skips on the other, so the judge reads both runs together.
step_mobile() {
  local mobile_skip_ui=$SKIP_UI
  [[ "${1:-}" == "--no-ui" ]] && mobile_skip_ui=1
  local scheme="PestoMobile" label="iOS unit + UI tests (iPhone, iPad)" extra=()
  if [[ "${PESTO_SKIP_MOBILE:-0}" == "1" ]]; then
    record "iOS tests" "SKIP" "PESTO_SKIP_MOBILE (nothing the iOS app builds from changed)"
    return
  fi
  if [[ $mobile_skip_ui -eq 1 ]]; then
    scheme="PestoMobileCITests"; label="iOS unit tests (iPhone, iPad)"; extra=(--no-ui)
  fi
  local device name failed=0 missing=()
  # CI runs the iPhone's unit tests only: its runner's iPad simulator hangs (the service hub disconnects) and both
  # devices run past the job's time limit. The local gate runs both, with the UI tests.
  local devices=("iPhone 17:phone" "iPad Air 11-inch (M4):pad")
  if [[ -n "${CI:-}" ]]; then
    devices=("iPhone 17:phone"); extra+=(--phone-only); label="iOS unit tests (iPhone; iPad in the local gate)"
  fi
  # Read whole before grep: `simctl | grep -q` under pipefail can end with simctl's SIGPIPE and miss a match.
  local available
  available="$(xcrun simctl list devices available 2>/dev/null || true)"
  for device in "${devices[@]}"; do
    grep -qF "    ${device%:*} (" <<<"$available" || missing+=("${device%:*}")
  done
  if [[ ${#missing[@]} -gt 0 ]]; then
    # The iOS part of CI exists to run these tests, so there a missing simulator fails rather than passing empty.
    if [[ -n "${CI:-}" && "$STAGE" != "mobile" ]]; then
      record "$label" "SKIP" "no simulator on this runner: ${missing[*]}"
    else
      record "$label" "FAIL" "no simulator named ${missing[*]} (Xcode > Settings > Components, docs/development.md)"
    fi
    return
  fi
  [[ -n "${CI:-}" ]] && echo '{}' >"$LOGS/mobile-pad.json"
  local action="test" target_flags=()
  if [[ $mobile_skip_ui -eq 0 && -z "${CI:-}" ]]; then
    extra+=(--pad-ui-only)
  fi
  local mobile_env=()
  if [[ -n "${CI:-}" ]]; then
    mobile_env=(TEST_RUNNER_PESTO_CI=1 "TEST_RUNNER_PESTO_SYNC_PERF_CLIPS=${PESTO_SYNC_PERF_CLIPS:-200}")
  fi
  local mobile_summaries=() mobile_failures=()
  for device in "${devices[@]}"; do
    name="${device##*:}"
    if [[ "$name" == "pad" && $mobile_skip_ui -eq 0 ]]; then
      target_flags=(-only-testing:PestoMobileUITests)
      [[ $failed -eq 0 ]] && action="test-without-building"
    else
      action="test"
      target_flags=()
    fi
    if [[ $mobile_skip_ui -eq 0 ]]; then
      target_flags+=(
        -skip-testing:PestoMobileUITests/AppStorePreviewTests
        -skip-testing:PestoMobileUITests/KeyboardMovieUITests
        -skip-testing:PestoMobileUITests/CrossPlatformSyncUITests
        -skip-testing:PestoMobileUITests/MobileScrollPerformanceTests # 5,000-clip stress runs: make bench-ios-device
        -skip-testing:PestoMobileUITests/StoreFilmTests
        -skip-testing:PestoMobileUITests/StoreSetTests
      )
    fi
    printf '==> [%s] mobile (%s, %s)\n' "$(date '+%H:%M:%S')" "${device%:*}" "$action"
    # Pre-boot reset: shut down any lingering instance of this simulator before launching xcodebuild so a stale
    # CoreSimulator state never wedges the next stage, and shut it back down afterwards so only one runs at a time.
    shutdown_simulator "${device%:*}"
    # The test process sees only TEST_RUNNER_* variables: PESTO_CI tells hardware budgets they run on a shared runner.
    local mcode=0
    local mobile_timeout="${VERIFY_MOBILE_TIMEOUT_SECONDS:-2700}"
    run_logged "$LOGS/mobile-$name.log" run_with_timeout "$mobile_timeout" env ${mobile_env[@]+"${mobile_env[@]}"} xcodebuild -project Pesto.xcodeproj -scheme "$scheme" -configuration Debug \
      -derivedDataPath .build/xcode-ios-app -destination "platform=iOS Simulator,name=${device%:*}" \
      ${target_flags[@]+"${target_flags[@]}"} \
      -retry-tests-on-failure -test-iterations 2 \
      -resultBundlePath "$LOGS/mobile-$name.xcresult" "$action" || { mcode=$?; failed=1; }
    shutdown_simulator "${device%:*}"
    xcrun xcresulttool get test-results tests --path "$LOGS/mobile-$name.xcresult" --compact \
      >"$LOGS/mobile-$name.json" 2>/dev/null || echo '{}' >"$LOGS/mobile-$name.json"
    local parsed_mobile
    parsed_mobile="$(python3 scripts/verify_failures.py --mobile-tree "$LOGS/mobile-$name.json" 2>/dev/null || true)"
    local counts
    counts="$(head -1 <<<"$parsed_mobile")"
    [[ -n "$counts" ]] && mobile_summaries+=("$name: $counts")
    while IFS= read -r fline; do
      [[ -n "$fline" ]] && mobile_failures+=("$name: $fline")
    done < <(grep '^FAILED:' <<<"$parsed_mobile" || true)
  done
  local judged judged_code
  judged="$(python3 scripts/verify_judge.py mobile "$LOGS/mobile-phone.json" "$LOGS/mobile-pad.json" ${extra[@]+"${extra[@]}"})"
  judged_code=$?
  if [[ $failed -ne 0 ]]; then
    if [[ ${#mobile_failures[@]} -gt 0 ]]; then
      printf '%s\n' "${mobile_failures[@]}" >>"$LOGS/failures.txt"
      record "$label" "FAIL" "${mobile_summaries[*]} | $(printf '%s; ' "${mobile_failures[@]:0:3}")"
    else
      grep -hE '^/.*error:|xcodebuild: error:' "$LOGS"/mobile-*.log | head -n 20 | cut -c1-240 >>"$LOGS/failures.txt"
      record "$label" "FAIL" "$(grep -hE '^/.*error:|xcodebuild: error:' "$LOGS"/mobile-*.log | head -3 | tr '\n' ' ')"
    fi
  elif [[ $judged_code -ne 0 ]]; then
    record "$label" "FAIL" "$(echo "$judged" | tr '\n' ' ')"
  else
    record "$label" "PASS" "$judged${mobile_summaries:+ (${mobile_summaries[*]})}"
  fi
}

step_hosted_and_ui() {
  # The suites that only draw pictures (make pictures, make teaser-frames) judge no behavior and take 8 minutes.
  UI_SKIP_ARGS=(
    -skip-testing:PestoUITests/MarketingScreenshotTests
    -skip-testing:PestoUITests/DocScreenshotTests
    -skip-testing:PestoUITests/TeaserFramesTests
    -skip-testing:PestoUITests/ChapterFramesTests
    -skip-testing:PestoUITests/WebFilmTests
    -skip-testing:PestoUITests/SearchMovieTests
    -skip-testing:PestoUITests/SyncMovieTests
    -skip-testing:PestoUITests/CrossPlatformSyncUITests
  )
  TEST_LABEL="hosted + UI tests"
  if [[ $SKIP_UI -eq 1 ]]; then
    UI_SKIP_ARGS=(-skip-testing:PestoUITests)
    TEST_LABEL="hosted tests (UI skipped)"
  fi
  make generate >"$LOGS/generate.log" 2>&1
  # The card pictures are only comparable on the macOS that drew them: run them there, say so when they are skipped.
  SNAP_SKIP_ARGS=(-skip-testing:PestoSnapshotTests)
  RUNS_SNAPSHOTS=0
  local snapshot_note
  if snapshot_note="$(scripts/snapshot-os.sh)"; then
    SNAP_SKIP_ARGS=()
    RUNS_SNAPSHOTS=1
  fi
  set_stale_runner_aside
  # `caffeinate -dis` keeps a display awake but does not wake one that is already asleep, and OverlayPerformanceTests
  # hangs against a sleeping display; -u declares user activity, which does.
  caffeinate -u -t 3 2>/dev/null || true
  # Ensure a wide-menu app (such as Xcode) is not frontmost and crowding Pesto's status item behind the notch.
  osascript -e 'tell application "Finder" to activate' 2>/dev/null || true
  local result="$LOGS/tests.xcresult"
  # Ad-hoc signing: an unsigned test runner is killed on launch. The app needs no entitlements, so no
  # Apple account or provisioning profile is needed.
  # xcodebuild forwards TEST_RUNNER_* variables to the test process (a plain CI variable does not reach the app host).
  local ci_flag=()
  [[ -n "${CI:-}" ]] && ci_flag=(TEST_RUNNER_PESTO_CI=1 TEST_RUNNER_PESTO_DISABLE_TEXT_RECOGNITION=1)
  # A test host that dies of SIGTERM mid-run (2026-10-15, twice in 15 s) left no trace of what else was running:
  # sample the build and test processes so the next one can be matched against what was running (concurrent.log).
  # It ends with the gate, or a killed gate would leave it behind, holding the locks.
  ( while kill -0 $$ 2>/dev/null; do
      { date '+%H:%M:%S'; pgrep -fl 'xcodebuild|swift-build|swift-frontend|bench-latency|Pesto' | cut -c1-140; } >>"$LOGS/concurrent.log"
      sleep 5
    done ) &
  local sampler=$!
  local hosted_timeout="${VERIFY_HOSTED_TIMEOUT_SECONDS:-4500}"
  run_with_timeout "$hosted_timeout" env ${ci_flag[@]+"${ci_flag[@]}"} TEST_RUNNER_PESTO_SCREENSHOT_DIR="$PWD/$SHOTS" xcodebuild \
    -project Pesto.xcodeproj -scheme Pesto -configuration Debug \
    -destination 'platform=macOS' -derivedDataPath "$DERIVED" \
    ${TEST_SIGN_ARGS[@]+"${TEST_SIGN_ARGS[@]}"} \
    ${SNAP_SKIP_ARGS[@]+"${SNAP_SKIP_ARGS[@]}"} \
    ${UI_SKIP_ARGS[@]+"${UI_SKIP_ARGS[@]}"} \
    -retry-tests-on-failure -test-iterations 2 \
    -resultBundlePath "$result" \
    test >"$LOGS/tests.log" 2>&1
  local code=$?
  kill "$sampler" 2>/dev/null; wait "$sampler" 2>/dev/null

  local summary="$LOGS/tests-summary.json"
  xcrun xcresulttool get test-results summary --path "$result" --compact >"$summary" 2>/dev/null
  python3 scripts/verify_failures.py "$summary" >>"$LOGS/failures.txt" 2>/dev/null
  local crashed_note=""
  if [[ $code -ne 0 ]]; then
    if crashed_note="$(retry_host_crashes "$summary")"; then
      code=0
      grep -v 'Test crashed with signal' "$LOGS/failures.txt" >"$LOGS/failures.txt.kept" || true
      mv "$LOGS/failures.txt.kept" "$LOGS/failures.txt"
    else
      crashed_note=""
    fi
  fi

  python3 - "$summary" "$LOGS/tests.log" <<'PY' >"$LOGS/tests-parsed.txt"
import json, re, sys
summary = json.load(open(sys.argv[1])) if sys.argv[1] else {}
log = open(sys.argv[2], errors="replace").read()
print("passed=%s failed=%s expected=%s skipped=%s" % (
    summary.get("passedTests", "?"), summary.get("failedTests", "?"),
    summary.get("expectedFailures", "?"), summary.get("skippedTests", "?")))
failures = summary.get("testFailures") or []
for f in failures[:8]:
    print("FAILED: %s: %s" % (f.get("testName", "?"), f.get("failureText", "")[:160]))
PY
  local tree="$LOGS/tests-tree.json" judged="" judged_code=0
  xcrun xcresulttool get test-results tests --path "$result" --compact >"$tree" 2>/dev/null
  judge_args=()
  [[ $SKIP_UI -eq 1 ]] && judge_args=(--no-ui)
  [[ $RUNS_SNAPSHOTS -eq 1 ]] && judge_args+=(--snapshots)
  judged="$(python3 scripts/verify_judge.py hosted "$tree" ${judge_args[@]+"${judge_args[@]}"} 2>&1)"
  judged_code=$?
  local parsed
  parsed="$(head -1 "$LOGS/tests-parsed.txt" 2>/dev/null)"
  local failed_lines
  failed_lines="$(grep '^FAILED:' "$LOGS/tests-parsed.txt" 2>/dev/null | head -3 | tr '\n' ' ')"

  local warnings
  warnings="$(project_warnings "$LOGS/tests.log")"
  if [[ -n "$warnings" ]]; then
    record "test build warnings" "FAIL" "$(echo "$warnings" | wc -l | tr -d ' ') warnings: $(echo "$warnings" | head -3 | cut -c1-120 | tr '\n' ' ')"
  fi

  if [[ $code -eq 0 && $judged_code -eq 0 ]]; then
    record "$TEST_LABEL" "PASS" "$parsed; $(echo "$judged" | head -1)${crashed_note:+; $crashed_note}"
  elif [[ $code -eq 0 ]]; then
    record "$TEST_LABEL" "FAIL" "$(echo "$judged" | tr '\n' ' ')"
  else
    record "$TEST_LABEL" "FAIL" "${parsed} ${failed_lines}"
  fi

  if [[ $RUNS_SNAPSHOTS -eq 1 ]]; then
    record "snapshots" "PASS" "$snapshot_note"
  else
    record "snapshots" "SKIP" "$snapshot_note"
  fi

  export_screenshots "$result"
}

export_screenshots() {
  local result="$1"
  local raw="$LOGS/attachments"
  mkdir -p "$raw" "$SHOTS"
  xcrun xcresulttool export attachments --path "$result" --output-path "$raw" >/dev/null 2>&1
  python3 - "$raw" "$SHOTS" <<'PY'
import json, os, re, shutil, sys
raw, out = sys.argv[1], sys.argv[2]
manifest = json.load(open(os.path.join(raw, "manifest.json")))
count = 0
for test in manifest:
    test_name = re.sub(r"[^A-Za-z0-9_]", "", test.get("testIdentifier", "test").split("/")[-1])
    for att in test.get("attachments", []):
        name = att.get("suggestedHumanReadableName", "")
        # Keep our named PNG steps and failure dumps; skip system attachments (recordings, UI snapshots).
        if name.startswith(("Debug description", "App UI hierarchy", "UI Snapshot", "Screen Recording")):
            continue
        src = os.path.join(raw, att["exportedFileName"])
        step = re.sub(r"_0_[0-9A-F-]{36}(\.\w+)?$", "", name)
        ext = ".png" if src.endswith(".png") else ".txt" if src.endswith(".txt") else ""
        if not ext:
            continue
        dest_dir = os.path.join(out, test_name)
        os.makedirs(dest_dir, exist_ok=True)
        shutil.copyfile(src, os.path.join(dest_dir, step + ext))
        count += 1
print(count)
PY
  # The raw export includes a full-screen recording of the desktop; keep only the curated copies.
  find "$raw" -type f -delete
  find "$raw" -type d -empty -delete 2>/dev/null
}

step_scoped() {
  python3 scripts/verify_scope.py >"$LOGS/scope-plan.json"
  local run_core core_filter run_hosted run_ui run_mobile
  run_core="$(python3 -c 'import json,sys; print("1" if json.load(open(sys.argv[1])).get("run_core") else "0")' "$LOGS/scope-plan.json")"
  core_filter="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("core_filter") or "")' "$LOGS/scope-plan.json")"
  run_hosted="$(python3 -c 'import json,sys; print("1" if json.load(open(sys.argv[1])).get("run_hosted") else "0")' "$LOGS/scope-plan.json")"
  run_ui="$(python3 -c 'import json,sys; print("1" if json.load(open(sys.argv[1])).get("run_ui") else "0")' "$LOGS/scope-plan.json")"
  run_mobile="$(python3 -c 'import json,sys; print("1" if json.load(open(sys.argv[1])).get("run_mobile") else "0")' "$LOGS/scope-plan.json")"
  if [[ "$run_core" == "1" ]]; then
    if [[ -n "$core_filter" ]]; then
      if swift test --filter "$core_filter" >"$LOGS/core.log" 2>&1; then
        record "scoped core tests" "PASS" "$core_filter"
      else
        record "scoped core tests" "FAIL" "$core_filter"
      fi
    else
      step_core
    fi
  fi
  step_build
  if [[ "$run_hosted" == "1" ]]; then
    make generate >"$LOGS/generate.log" 2>&1
    set_stale_runner_aside
    caffeinate -u -t 3 2>/dev/null || true
  # Ensure a wide-menu app (such as Xcode) is not frontmost and crowding Pesto's status item behind the notch.
  osascript -e 'tell application "Finder" to activate' 2>/dev/null || true
    local only_args=()
    while IFS= read -r suite; do
      [[ -n "$suite" ]] && only_args+=("-only-testing:$suite")
    done < <(python3 -c 'import json,sys; [print(s) for s in json.load(open(sys.argv[1])).get("only_testing", [])]' "$LOGS/scope-plan.json")
    if ! scripts/snapshot-os.sh >/dev/null 2>&1; then
      local filtered_args=()
      for arg in "${only_args[@]}"; do
        [[ "$arg" != "-only-testing:PestoSnapshotTests"* ]] && filtered_args+=("$arg")
      done
      only_args=("${filtered_args[@]}")
    fi
    local result="$LOGS/tests.xcresult"
    local label="scoped hosted tests"
    [[ "$run_ui" == "1" ]] && label="scoped hosted + UI tests"
    if env TEST_RUNNER_PESTO_SCREENSHOT_DIR="$PWD/$SHOTS" xcodebuild \
      -project Pesto.xcodeproj -scheme Pesto -configuration Debug \
      -destination 'platform=macOS' -derivedDataPath "$DERIVED" \
      ${TEST_SIGN_ARGS[@]+"${TEST_SIGN_ARGS[@]}"} \
      "${only_args[@]}" \
      -resultBundlePath "$result" \
      test >"$LOGS/tests.log" 2>&1; then
      record "$label" "PASS" "${only_args[*]}"
    else
      xcrun xcresulttool get test-results summary --path "$result" --compact >"$LOGS/tests-summary.json" 2>/dev/null
      python3 scripts/verify_failures.py "$LOGS/tests-summary.json" >>"$LOGS/failures.txt" 2>/dev/null
      record "$label" "FAIL" "${only_args[*]}"
    fi
  fi
  if [[ "$run_mobile" == "1" ]]; then
    make generate >>"$LOGS/generate.log" 2>&1
    step_mobile --no-ui
  fi
}

if [[ $SCOPED -eq 1 ]]; then
  step_lint
  if [[ $FAIL_FAST -eq 1 ]] && any_failed; then
    record "early exit" "SKIP" "stopped after first failure (pass --keep-going to run all steps)"
  else
    step_scoped
  fi
else
  make generate >"$LOGS/generate.log" 2>&1
  export PESTO_SKIP_GENERATE=1

  parallel_pids=()
  if wants lint; then
    if already_passed lint; then
      RECORD_FILE="$LOGS/rec-lint" record "lint" "PASS" "resumed from $RESUME_DIR"
    else
      RECORD_FILE="$LOGS/rec-lint" step_lint &
      parallel_pids+=($!)
    fi
  fi
  if wants build; then
    if already_passed build; then
      RECORD_FILE="$LOGS/rec-build" record "build (Debug, warnings as errors)" "PASS" "resumed from $RESUME_DIR"
    else
      RECORD_FILE="$LOGS/rec-build" step_build &
      parallel_pids+=($!)
    fi
  fi
  if wants release; then
    if already_passed release; then
      RECORD_FILE="$LOGS/rec-release" record "release build (hardened runtime)" "PASS" "resumed from $RESUME_DIR"
    else
      RECORD_FILE="$LOGS/rec-release" step_release_build &
      parallel_pids+=($!)
    fi
  fi

  [[ ${#parallel_pids[@]} -gt 0 ]] && wait "${parallel_pids[@]}"
  ingest_records "$LOGS/rec-lint" "$LOGS/rec-build" "$LOGS/rec-release"
  # Run Core tests after xcodebuild finishes so Release -O compilation never starves sub-100ms timing checks.
  if [[ $FAIL_FAST -eq 1 ]] && any_failed; then
    record "early exit" "SKIP" "stopped after first failure (pass --keep-going to run all steps)"
  else
    if wants core; then
      if already_passed core; then
        record "core tests" "PASS" "resumed from $RESUME_DIR"
      else
        RECORD_FILE="$LOGS/rec-core" step_core
        ingest_records "$LOGS/rec-core"
      fi
    fi
    for step_pair in "memory:step_memory" "memory_pictures:step_memory_pictures" "shelf_bench:step_shelf_bench" "first_open:step_first_open" "hosted:step_hosted_and_ui" "mobile:step_mobile"; do
      if [[ $FAIL_FAST -eq 1 ]] && any_failed; then
        record "early exit" "SKIP" "stopped after first failure (pass --keep-going to run all steps)"
        break
      fi
      local_step="${step_pair%%:*}"
      local_fn="${step_pair#*:}"
      if wants "$local_step"; then
        if already_passed "$local_step"; then
          for artifact in tests-summary.json tests-tree.json mobile-phone.json mobile-pad.json; do
            [[ -f "$RESUME_DIR/$artifact" && ! -f "$LOGS/$artifact" ]] && cp "$RESUME_DIR/$artifact" "$LOGS/$artifact"
          done
          record "$(step_label_for_resume "$local_step")" "PASS" "resumed from $RESUME_DIR"
        elif carried_over "$local_step"; then
          record "$(step_label_for_resume "$local_step")" "PASS" "carried from ${CARRIED_BASE:0:12}: nothing changed that it runs on"
        else
          [[ "$local_step" == "memory_pictures" ]] && export PESTO_SKIP_PROFILE_BUILD=1
          "$local_fn"
        fi
      fi
    done
  fi
fi

summarize() {
  echo
  echo "=== verify summary ($RUN) ==="
  for i in "${!NAMES[@]}"; do
    printf '%-4s  %-36s %s\n' "${STATUS[$i]}" "${NAMES[$i]}" "${DETAIL[$i]}"
  done
  if [[ -n "$STAGE" ]]; then
    echo "stage: $STAGE only ($PLAN); the other stages run in their own CI jobs, so this is not the whole gate"
  elif [[ $FAST -eq 1 ]]; then
    echo "SKIP  hosted + UI tests                (--fast)"
  elif [[ -d "$SHOTS" ]]; then
    echo "screenshots: $SHOTS ($(find "$SHOTS" -name '*.png' | wc -l | tr -d ' ') PNGs)"
  fi
  if [[ -s "$LOGS/failures.txt" ]]; then
    echo "failures: $LOGS/failures.txt ($(wc -l <"$LOGS/failures.txt" | tr -d ' ') lines); re-run only the failed tests: scripts/verify-rerun-failed.sh"
  fi
  echo "logs: $LOGS   elapsed: $((SECONDS - SECONDS_TOTAL)) s"
  if [[ $FAILED -eq 0 ]]; then echo "RESULT: PASS"; else echo "RESULT: FAIL"; fi
}

FAILED=0
for i in "${!NAMES[@]}"; do
  [[ "${STATUS[$i]}" == "FAIL" ]] && FAILED=1
done

write_receipt() {
  local receipt=".build/verify-receipt.json"
  local meta="$LOGS/run-meta.json"
  local full_gate="false"
  [[ $FAST -eq 0 && $SKIP_UI -eq 0 && $SCOPED -eq 0 && $LOCAL_ONLY -eq 0 && -z "$STAGE" ]] && full_gate="true"
  local i
  for i in "${!NAMES[@]}"; do
    [[ "${STATUS[$i]}" == "SKIP" && "${NAMES[$i]}" != "snapshots" ]] && full_gate="false"
  done
  local local_gate="false"
  [[ $LOCAL_ONLY -eq 1 && $FAST -eq 0 && $SKIP_UI -eq 0 && $SCOPED -eq 0 && -z "$STAGE" ]] && local_gate="true"
  local scoped_str="false"
  [[ $SCOPED -eq 1 ]] && scoped_str="true"
  local skip_ui_str="false"
  [[ $SKIP_UI -eq 1 ]] && skip_ui_str="true"
  local snapshots_str="false"
  [[ $RUNS_SNAPSHOTS -eq 1 ]] && snapshots_str="true"
  local dirty="false"
  [[ -n "$(git status --porcelain -uno 2>/dev/null)" ]] && dirty="true"
  local tree commit timestamp result_str
  tree="$(git rev-parse 'HEAD^{tree}' 2>/dev/null || echo "")"
  commit="$(git rev-parse HEAD 2>/dev/null || echo "")"
  timestamp="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  result_str="FAIL"
  [[ $FAILED -eq 0 ]] && result_str="PASS"
  local steps_tsv="$LOGS/steps.tsv"
  : >"$steps_tsv"
  for i in "${!NAMES[@]}"; do
    printf '%s\t%s\n' "${NAMES[$i]}" "${STATUS[$i]}" >>"$steps_tsv"
  done
  python3 - "$receipt" "$meta" "$steps_tsv" "$tree" "$commit" "$dirty" "$full_gate" "$local_gate" "$scoped_str" "$skip_ui_str" "$snapshots_str" "$result_str" "$RUN" "$timestamp" "$CARRIED_BASE" "$CARRIED_STEPS" "${RESULTS_FROM:-$timestamp}" <<'PY'
import json, pathlib, sys
(
    path,
    meta_path,
    steps_tsv,
    tree,
    commit,
    dirty,
    full_gate,
    local_gate,
    scoped,
    skip_ui,
    runs_snapshots,
    result,
    run,
    ts,
    carried_base,
    carried_steps,
    results_from,
) = sys.argv[1:18]
carried = {"commit": carried_base, "steps": carried_steps.split()} if carried_steps else None
payload = {
    "tree": tree,
    "commit": commit,
    "dirty": dirty == "true",
    "full_gate": full_gate == "true",
    "result": result,
    "run": run,
    "timestamp": ts,
    "results_from": results_from,
}
if local_gate == "true":
    payload["local_gate"] = True
if scoped == "true":
    payload["scoped"] = True
if carried:
    payload["carried"] = carried
with open(path, "w") as f:
    json.dump(payload, f, indent=2)
    f.write("\n")

steps = []
for line in pathlib.Path(steps_tsv).read_text().splitlines():
    if "\t" in line:
        name, status = line.split("\t", 1)
        steps.append({"name": name, "status": status})
meta_payload = {
    "run": run,
    "tree": tree,
    "commit": commit,
    "dirty": dirty == "true",
    "full_gate": full_gate == "true",
    "local_gate": local_gate == "true",
    "scoped": scoped == "true",
    "skip_ui": skip_ui == "true",
    "runs_snapshots": runs_snapshots == "true",
    "steps": steps,
    "timestamp": ts,
    "results_from": results_from,
}
if carried:
    meta_payload["carried"] = carried
with open(meta_path, "w") as f:
    json.dump(meta_payload, f, indent=2)
    f.write("\n")
PY
  if [[ "$result_str" == "PASS" && ("$full_gate" == "true" || "$local_gate" == "true") && "$dirty" == "false" && -n "$commit" ]]; then
    git notes --ref=verify add -f -F "$receipt" HEAD 2>/dev/null || true
  fi
}

write_receipt
summarize | tee "$LOGS/SUMMARY.txt"
exit $FAILED
