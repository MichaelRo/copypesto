#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Sourced, before any `cd`, by scripts whose work another job on the same Mac can spoil (docs/testing.md, "One heavy job
# at a time"):
#
#   source "$(dirname "$0")/lib-lock.sh"
#   take_locks heavy screen -- "$@"
#
# The tool is `mac-lock`, which a maintainer may have in ~/.local/bin. Without it, on a runner, or with MAC_LOCK=off,
# everything runs without a lock.
LOCK_SCRIPT="$(cd "$(dirname "$0")" && pwd)/$(basename "$0")"

lock_tool() {
  local tool="${HOME:-}/.local/bin/mac-lock"
  [ -z "${CI:-}" ] && [ "${MAC_LOCK:-}" != off ] && [ -x "$tool" ] && printf '%s' "$tool"
}

# Starts this script again as a job that holds the locks, or ends it with 75 if one is busy. `exec` keeps the process, so
# the script knows its second start by the process id.
take_locks() {
  local names=() tool
  while [ "$1" != -- ]; do names+=("$1"); shift; done
  shift
  if [ "${MAC_LOCK_PID:-}" = "$$" ] && [ "${MAC_LOCK_ASKED:-}" = "${names[*]}" ]; then return 0; fi
  tool="$(lock_tool)" || return 0
  exec "$tool" run "${names[@]}" --label "$(basename "$LOCK_SCRIPT")${*:+ $*}" -- "$BASH" "$LOCK_SCRIPT" "$@"
}

# Becomes another command that holds the locks.
exec_locked() {
  local names=() tool
  while [ "$1" != -- ]; do names+=("$1"); shift; done
  shift
  if tool="$(lock_tool)"; then exec "$tool" run "${names[@]}" -- "$@"; fi
  exec "$@"
}
