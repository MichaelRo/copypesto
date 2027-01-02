#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Runs one command with locks, for the Makefile: scripts/with-locks.sh heavy screen -- <command>
set -euo pipefail
source "$(dirname "$0")/lib-lock.sh"
exec_locked "$@"
