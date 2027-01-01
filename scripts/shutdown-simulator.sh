#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Sourced by `verify.sh`: `shutdown_simulator <name>` shuts down every available simulator with exactly that name.
# One that stays booted for days stops saving settings: its cfprefsd keeps a folder open for each throwaway test
# domain, and at its 256-file limit every write fails, so a value a test left for the next launch is gone.
shutdown_simulator() {
  local devices udid
  devices="$(xcrun simctl list devices available)" || return 1
  while IFS= read -r udid; do
    [[ -n "$udid" ]] || continue
    # simctl reports an error for a simulator that is already shut down.
    xcrun simctl shutdown "$udid" 2>/dev/null || true
  done < <(NAME="$1" awk '
    index($0, "    " ENVIRON["NAME"] " (") == 1 && match($0, /\([0-9A-Fa-f-]{36}\)/) {
      print substr($0, RSTART + 1, RLENGTH - 2)
    }' <<<"$devices")
}
