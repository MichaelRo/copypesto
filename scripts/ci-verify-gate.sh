#!/bin/bash
# SPDX-License-Identifier: MIT
# The `verify` check main's ruleset waits for: every part of CI succeeded, or was skipped for a reason the workflow
# states. Reads the parts' results from the environment (ci.yml's `verify` job sets them):
#
#   DETECT LINT_CORE BUILD_HOSTED IOS_UNIT   success | failure | cancelled | skipped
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
if [ "${SEEN:-}" = "true" ]; then
    echo "This exact content already passed; every part was skipped."
    check lint-core "${LINT_CORE:-}" yes
    check build-hosted "${BUILD_HOSTED:-}" yes
    check ios-unit "${IOS_UNIT:-}" yes
else
    check lint-core "${LINT_CORE:-}" no
    check build-hosted "${BUILD_HOSTED:-}" no
    if [ "${IOS_CHANGED:-}" = "true" ]; then check ios-unit "${IOS_UNIT:-}" no; else check ios-unit "${IOS_UNIT:-}" yes; fi
fi
exit "$fail"
