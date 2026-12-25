#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Selects the newest available iOS Simulator runtime (preferring full device-type support over single-device runtimes)
# and a compatible device type from that runtime's supportedDeviceTypes.
# Usage:
#   scripts/pick-ios-simulator.sh --runtime
#   scripts/pick-ios-simulator.sh --device-type <regex> [--runtime-id <id>]
set -euo pipefail

mode="${1:-}"
shift || true

case "$mode" in
  --runtime)
    xcrun simctl list runtimes available -j | python3 -c '
import json, sys
runtimes = [
    r for r in json.load(sys.stdin)["runtimes"]
    if r.get("isAvailable") and r["identifier"].startswith("com.apple.CoreSimulator.SimRuntime.iOS-")
]
runtimes.sort(key=lambda r: (tuple(int(p) for p in r["version"].split(".")), len(r.get("supportedDeviceTypes", []))))
print(runtimes[-1]["identifier"] if runtimes else "")
'
    ;;
  --device-type)
    pattern="${1:-}"
    [ -n "$pattern" ] || { echo "pick-ios-simulator.sh: --device-type requires a regex" >&2; exit 2; }
    shift
    runtime_id=""
    if [ "${1:-}" = "--runtime-id" ]; then
      [ $# -ge 2 ] || { echo "pick-ios-simulator.sh: --runtime-id requires a value" >&2; exit 2; }
      runtime_id="$2"
      shift 2
    fi
    if [ -z "$runtime_id" ]; then
      runtime_id="$("$0" --runtime)"
    fi
    xcrun simctl list runtimes available -j | python3 -c '
import json, re, sys
rt_id, pat = sys.argv[1], re.compile(sys.argv[2])
runtimes = json.load(sys.stdin)["runtimes"]
supported = next((r.get("supportedDeviceTypes", []) for r in runtimes if r["identifier"] == rt_id), [])
# Runtimes list their device types in no fixed order: the highest numbers in the name are the newest device.
matches = [d["identifier"] for d in sorted(
    (d for d in supported if pat.search(d["name"])), key=lambda d: [int(n) for n in re.findall(r"\d+", d["name"])]
)]
print(matches[-1] if matches else "")
' "$runtime_id" "$pattern"
    ;;
  *)
    echo "Usage: scripts/pick-ios-simulator.sh (--runtime | --device-type <regex> [--runtime-id <id>])" >&2
    exit 2
    ;;
esac
