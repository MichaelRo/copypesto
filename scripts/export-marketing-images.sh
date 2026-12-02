#!/bin/bash
# SPDX-License-Identifier: MIT
# Copies the website screenshots from the newest UI-test result into .build/marketing/, named as the test
# attached them (hero-light@2x.png, 01-shelf-dark@2x.png, ...). Run by `make marketing-images`; never resamples.
# The frames of the loops (loop-<scene>-<mode>-<nn>-<ms>@2x) go to .build/marketing/loops/ for encode-marketing-loops.sh.
# The website repo takes them from there: scripts/marketing/copy-from-app.sh in that repo.
set -euo pipefail
cd "$(dirname "$0")/.."

RESULT=${1:-$(ls -td .build/xcode/Logs/Test/*.xcresult 2>/dev/null | head -1 || true)}
[ -n "$RESULT" ] || { echo "no UI-test result in .build/xcode/Logs/Test; run make marketing-images" >&2; exit 1; }

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer} \
  xcrun xcresulttool export attachments --path "$RESULT" --output-path "$WORK" > /dev/null

OUT=.build/marketing
mkdir -p "$OUT"
python3 - "$WORK" "$OUT" "${2:-partial}" <<'PY'
import json, os, shutil, subprocess, sys
work, out, mode = sys.argv[1:]
tests = json.load(open(f"{work}/manifest.json"))
if mode == "complete":
    shots = (
        "hero hero-narrow 01-shelf 01-shelf-narrow 01-detail-cards "
        "02-search 02-search-parmesan 02-search-pine-nut 02-search-mortar 03-ask "
        "04-collections 04-collections-parmesan 04-collections-pine-nut 04-collections-mortar "
        "05-secrets 06-lock 07-privacy-pane 09-smart-clips "
        "theme-basil theme-parmesan theme-pine-nut theme-mortar"
    ).split()
    expected = {f"{shot}-{appearance}@2x" for shot in shots for appearance in ("light", "dark")}
    captured = {
        item["suggestedHumanReadableName"].split("_0_")[0]
        for test in tests for item in test["attachments"]
        if item["exportedFileName"].endswith(".png")
    }
    if missing := expected - captured:
        sys.exit(f"Missing marketing captures: {', '.join(sorted(missing))}")

count = 0
loops = 0
os.makedirs(f"{out}/loops", exist_ok=True)
for test in tests:
    for item in test["attachments"]:
        name = item["suggestedHumanReadableName"].split("_0_")[0]
        if "@2x" not in name or not item["exportedFileName"].endswith(".png"):
            continue
        if name.startswith("loop-"):
            shutil.copy(f"{work}/{item['exportedFileName']}", f"{out}/loops/{name}.png")
            loops += 1
            continue
        if count == 0 and os.path.exists(f"{out}/SOURCE"):
            os.unlink(f"{out}/SOURCE")
        target = f"{out}/{name}.png"
        shutil.copy(f"{work}/{item['exportedFileName']}", target)
        size = subprocess.run(["sips", "-g", "pixelWidth", "-g", "pixelHeight", target],
                              capture_output=True, text=True).stdout.split()
        print(f"{target}  {size[-3]} x {size[-1]}")
        count += 1
print(f"{count} images in {out}, {loops} loop frames in {out}/loops")
PY
