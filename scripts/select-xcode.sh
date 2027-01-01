#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Selects the newest Xcode installed on the machine (CI runners ship several). Prints the chosen path.
set -euo pipefail
newest="$(ls -d /Applications/Xcode*.app 2>/dev/null | sort -V | tail -1)"
[[ -n "$newest" ]] || { echo "no Xcode found in /Applications" >&2; exit 1; }
if [[ "${1:-}" == --print-developer-dir ]]; then
  printf '%s\n' "$newest/Contents/Developer"
  exit 0
fi
sudo xcode-select -s "$newest"
# The scripts fall back to /Applications/Xcode.app, which on a runner is an older Xcode than the one chosen here.
if [[ -n "${GITHUB_ENV:-}" ]]; then echo "DEVELOPER_DIR=$newest/Contents/Developer" >>"$GITHUB_ENV"; fi
echo "$newest"
xcodebuild -version
