#!/bin/bash
# SPDX-License-Identifier: MIT
# Runs a command up to <attempts> times, waiting <delay> seconds between tries, and exits with the last status.
# For services that fail once and then work (Apple's notary service), so the release job does not need a re-run.
#
#   scripts/retry.sh <attempts> <delay-seconds> command [arguments…]
set -uo pipefail

if [[ $# -lt 3 || ! "$1" =~ ^[1-9][0-9]*$ || ! "$2" =~ ^[0-9]+$ ]]; then
  echo "usage: scripts/retry.sh <attempts> <delay-seconds> command [arguments...]" >&2
  exit 2
fi
attempts="$1"
delay="$2"
shift 2

status=0
for ((attempt = 1; attempt <= attempts; attempt++)); do
  "$@" && exit 0
  status=$?
  if ((attempt < attempts)); then
    echo "retry.sh: attempt $attempt of $attempts failed (status $status); trying again in ${delay}s" >&2
    sleep "$delay"
  fi
done
echo "retry.sh: all $attempts attempts failed (status $status)" >&2
exit "$status"
