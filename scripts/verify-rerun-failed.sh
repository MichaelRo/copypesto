#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Re-runs only the hosted and UI tests that failed in a gate run (the newest, or the run folder given), the usual
# answer to the first-run "Timed out while enabling automation mode" failures. A partial run proves those tests and
# nothing else: only a full scripts/verify.sh counts as the gate.
#
#   scripts/verify-rerun-failed.sh [.build/verify/<run>]
set -uo pipefail
source "$(dirname "$0")/lib-lock.sh"
take_locks heavy screen -- "$@"
cd "$(dirname "$0")/.."

if [[ -z "${VERIFY_CAFFEINATED:-}" ]] && command -v caffeinate >/dev/null; then
  exec env VERIFY_CAFFEINATED=1 caffeinate -dis "$0" "$@"
fi

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
if pgrep -x Pesto >/dev/null; then
  echo "verify-rerun-failed.sh: Pesto is running. Quit it (menu bar icon > Quit Pesto) and run this again." >&2
  exit 2
fi

RUN_DIR="${1:-$(ls -td .build/verify/*/ 2>/dev/null | head -1)}"
SUMMARY="${RUN_DIR%/}/tests-summary.json"
META="${RUN_DIR%/}/run-meta.json"
MOBILE_SCHEME="PestoMobile"
if [[ -f "$META" ]] && python3 -c 'import json,sys; sys.exit(0 if json.load(open(sys.argv[1])).get("skip_ui") else 1)' "$META" 2>/dev/null; then
  MOBILE_SCHEME="PestoMobileCITests"
fi
[[ -f "$SUMMARY" || -f "$META" ]] || { echo "no tests-summary.json in '$RUN_DIR': run scripts/verify.sh first" >&2; exit 2; }

ONLY=()
# A gate that carried the Mac tests over (--since-pass) has no summary of them.
if [[ -f "$SUMMARY" ]]; then
  while IFS= read -r argument; do ONLY+=("$argument"); done < <(python3 scripts/verify_failures.py "$SUMMARY" --only-testing)
fi

mobile_failed_args() {
  local json="$1"
  [[ -f "$json" ]] || return 0
  python3 - "$json" <<'PY'
import json, pathlib, sys
sys.path.insert(0, str(pathlib.Path("scripts").resolve()))
import verify_judge
tree = json.loads(pathlib.Path(sys.argv[1]).read_text())
for bundle, ident, result, *_ in verify_judge.collect_cases(tree):
    if result == "Failed":
        print(f"-only-testing:{bundle}/{ident.removesuffix('()')}")
PY
}

PHONE_ONLY=()
while IFS= read -r argument; do [[ -n "$argument" ]] && PHONE_ONLY+=("$argument"); done < <(mobile_failed_args "${RUN_DIR%/}/mobile-phone.json")
PAD_ONLY=()
while IFS= read -r argument; do [[ -n "$argument" ]] && PAD_ONLY+=("$argument"); done < <(mobile_failed_args "${RUN_DIR%/}/mobile-pad.json")

if [[ ${#ONLY[@]} -eq 0 && ${#PHONE_ONLY[@]} -eq 0 && ${#PAD_ONLY[@]} -eq 0 ]]; then
  echo "nothing failed in $RUN_DIR"
  exit 0
fi

STAMP="$(date +%Y%m%d-%H%M%S)"
make generate >/dev/null 2>&1
caffeinate -u -t 3 2>/dev/null || true
CODE=0

if [[ ${#ONLY[@]} -gt 0 ]]; then
  echo "re-running ${#ONLY[@]} failed macOS test target(s) from $RUN_DIR"
  TEST_SIGN_ARGS=()
  if [[ -n "${CI:-}" ]] || ! security find-identity -v -p codesigning 2>/dev/null | grep -q "Apple Development"; then
    TEST_SIGN_ARGS=(CODE_SIGN_IDENTITY=- CODE_SIGNING_ALLOWED=YES CODE_SIGNING_REQUIRED=YES CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM=)
  fi
  RESULT="${RUN_DIR%/}/rerun-$STAMP.xcresult"
  LOG="${RUN_DIR%/}/rerun-$STAMP.log"
  env TEST_RUNNER_PESTO_SCREENSHOT_DIR="$PWD/.build/ui-screenshots/rerun-$STAMP" xcodebuild \
    -project Pesto.xcodeproj -scheme Pesto -configuration Debug \
    -destination 'platform=macOS' -derivedDataPath .build/xcode \
    ${TEST_SIGN_ARGS[@]+"${TEST_SIGN_ARGS[@]}"} \
    "${ONLY[@]}" -resultBundlePath "$RESULT" test >"$LOG" 2>&1 || CODE=1
  xcrun xcresulttool get test-results summary --path "$RESULT" --compact >"${RESULT%.xcresult}-summary.json" 2>/dev/null
  xcrun xcresulttool get test-results tests --path "$RESULT" --compact >"${RESULT%.xcresult}-tree.json" 2>/dev/null
  python3 - "${RESULT%.xcresult}-summary.json" <<'PY'
import json, sys
s = json.load(open(sys.argv[1]))
print("macOS: passed=%s failed=%s skipped=%s" % (s.get("passedTests", "?"), s.get("failedTests", "?"), s.get("skippedTests", "?")))
PY
  python3 scripts/verify_failures.py "${RESULT%.xcresult}-summary.json"
  echo "log: $LOG"
fi

rerun_mobile() {
  local label="$1" dest="$2"; shift 2
  local args=("$@")
  echo "re-running ${#args[@]} failed mobile-$label test(s) from $RUN_DIR"
  local mresult="${RUN_DIR%/}/rerun-$STAMP-mobile-$label.xcresult"
  local mlog="${RUN_DIR%/}/rerun-$STAMP-mobile-$label.log"
  xcodebuild -project Pesto.xcodeproj -scheme "$MOBILE_SCHEME" -configuration Debug \
    -derivedDataPath .build/xcode-ios-app -destination "platform=iOS Simulator,name=$dest" \
    "${args[@]}" -resultBundlePath "$mresult" test-without-building >"$mlog" 2>&1 || CODE=1
  xcrun xcresulttool get test-results summary --path "$mresult" --compact >"${mresult%.xcresult}-summary.json" 2>/dev/null
  xcrun xcresulttool get test-results tests --path "$mresult" --compact >"${mresult%.xcresult}-tree.json" 2>/dev/null
  python3 - "${mresult%.xcresult}-summary.json" "$label" <<'PY'
import json, sys
s = json.load(open(sys.argv[1]))
print("mobile-%s: passed=%s failed=%s skipped=%s" % (sys.argv[2], s.get("passedTests", "?"), s.get("failedTests", "?"), s.get("skippedTests", "?")))
PY
  echo "log: $mlog"
}

[[ ${#PHONE_ONLY[@]} -gt 0 ]] && rerun_mobile phone "iPhone 17" "${PHONE_ONLY[@]}"
[[ ${#PAD_ONLY[@]} -gt 0 ]] && rerun_mobile pad "iPad Air 11-inch (M4)" "${PAD_ONLY[@]}"

if [[ $CODE -eq 0 ]]; then
  if python3 scripts/verify_reconcile.py --repo "$PWD" --run-dir "${RUN_DIR%/}" --stamp "$STAMP"; then
    echo "RESULT: PASS (reconciled gate receipt written)"
  else
    echo "RESULT: PASS (partial run: not reconciled)"
  fi
else
  echo "RESULT: FAIL"
fi
exit $CODE
