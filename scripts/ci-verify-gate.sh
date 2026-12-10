#!/bin/bash
# SPDX-License-Identifier: MIT
# The `verify` check main's ruleset waits for: every part of CI succeeded, or was skipped for a reason the workflow
# states. Reads the parts' results from the environment (ci.yml's `verify` job sets them):
#
#   DETECT LINT_CORE BUILD_HOSTED IOS_UNIT REPO_SCANS   success | failure | cancelled | skipped
#   CODE_CHANGED                             false when no code changed, so every part was skipped
#   DOCS_CHANGED                             true when a file the repository scans read changed
#   IOS_CHANGED                              true when anything the iPhone and iPad app builds from changed
#   SEEN                                     true when this exact content already passed, so every part was skipped
set -uo pipefail

fail=0
check() {
    local name="$1" result="$2" skip_ok="$3"
    if [ "$result" = "success" ] || { [ "$result" = "skipped" ] && [ "$skip_ok" = "yes" ]; }; then
        echo "ok: $name $result"
    else
        echo "::error::$name: $result"
        fail=1
    fi
}

check detect-changes "${DETECT:-}" no
if [ "${DOCS_CHANGED:-}" = "true" ] && { [ "${CODE_CHANGED:-}" = "false" ] || [ "${SEEN:-}" = "true" ]; }; then
    check repo-scans "${REPO_SCANS:-}" no
else
    check repo-scans "${REPO_SCANS:-skipped}" yes
fi
if [ "${SEEN:-}" = "true" ] || [ "${CODE_CHANGED:-}" = "false" ]; then
    echo "No code to check, or this exact code already passed; every part was skipped."
    check lint-core "${LINT_CORE:-}" yes
    check build-hosted "${BUILD_HOSTED:-}" yes
    check ios-unit "${IOS_UNIT:-}" yes
else
    check lint-core "${LINT_CORE:-}" no
    check build-hosted "${BUILD_HOSTED:-}" no
    if [ "${IOS_CHANGED:-}" = "true" ]; then check ios-unit "${IOS_UNIT:-}" no; else check ios-unit "${IOS_UNIT:-}" yes; fi
fi
exit "$fail"
