#!/bin/bash
# SPDX-License-Identifier: MIT
# Runs a command and gives up on it after a number of seconds: the command and everything it started are stopped and
# the script exits 124 (the status of `timeout`, which macOS does not ship). Otherwise it exits with the command's own
# status.
#
#   scripts/run-with-deadline.sh <seconds> <command> [arguments...]
set -u
LIMIT=${1:?seconds}; shift
[ "$#" -gt 0 ] || { echo "run-with-deadline: no command" >&2; exit 2; }
FIRED=$(mktemp)
rm -f "$FIRED"

# Job control gives the command its own process group, so one signal reaches the whole tree. A helper that moves to a
# group of its own (xctrace's DTServiceHub) is outside it, so every descendant still attached is also listed before the
# kill, while it can still be found: once its parent dies it belongs to launchd.
descendants() {
  local child
  for child in $(pgrep -P "$1"); do
    echo "$child"
    descendants "$child"
  done
}
set -m
"$@" &
COMMAND=$!
(
  sleep "$LIMIT" </dev/null >/dev/null 2>&1
  : > "$FIRED"
  echo "run-with-deadline: gave up on '$1' after ${LIMIT}s" >&2
  TREE=$(descendants "$COMMAND")
  kill -TERM -- "-$COMMAND" $TREE 2>/dev/null
  sleep 5 </dev/null >/dev/null 2>&1
  # Only those still alive: in five seconds a pid that exited could have been given to an unrelated process.
  LEFT=$(for pid in $TREE; do kill -0 "$pid" 2>/dev/null && echo "$pid"; done)
  kill -KILL -- "-$COMMAND" $LEFT 2>/dev/null
) &
WATCHDOG=$!

wait "$COMMAND"
STATUS=$?
if [ -e "$FIRED" ]; then
  rm -f "$FIRED"
  exit 124
fi
pkill -P "$WATCHDOG" 2>/dev/null || true
kill -TERM -- "-$WATCHDOG" 2>/dev/null || kill "$WATCHDOG" 2>/dev/null
wait "$WATCHDOG" 2>/dev/null
exit "$STATUS"
