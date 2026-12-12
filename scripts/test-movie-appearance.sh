#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
set -eu
cd "$(dirname "$0")/.."
for script in scripts/{feature,search}-movie.sh; do
    grep -q 'TEST_RUNNER_PESTO_MOVIE_APPEARANCE' "$script"
    result=$(PESTO_MOVIE_APPEARANCE=invalid "$script" stacks 2>&1 || true)
    [[ "$result" == *"Choose light or dark"* ]]
done
