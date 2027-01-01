#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Sourced by the scripts that drive a `-UITestMode` Pesto: `uitest_command <work dir> <command>`.
# The app reads a command as soon as its .cmd file appears and then deletes it, so the file is written under another
# name and renamed: one created and filled in place can be read while it is still empty, and the command is lost.
uitest_command() {
  local queue="$1/commands" name
  mkdir -p "$queue"
  name="$(printf '%020d' "$(python3 -c 'import time;print(time.monotonic_ns())')")-$(uuidgen)"
  printf '%s' "$2" >"$queue/$name.pending"
  mv "$queue/$name.pending" "$queue/$name.cmd"
}
