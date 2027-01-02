#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Takes the picture of the Mac's shelf that stands behind the iPhone and iPad in the App Store picture about sync, with
# the same clips as theirs: scripts/store-mac.sh <file.png>. It drives real windows, so quit Pesto first.
set -euo pipefail
source "$(dirname "$0")/lib-lock.sh"
take_locks heavy screen -- "$@"
file="${1:?usage: scripts/store-mac.sh <file.png>}"
mkdir -p "$(dirname "$file")"
file="$(cd "$(dirname "$file")" && pwd)/$(basename "$file")"
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
if pgrep -x Pesto >/dev/null; then echo "store-mac.sh: Pesto is running. Quit it and run this again." >&2; exit 2; fi
mkdir -p .build
work="$(mktemp -d "$PWD/.build/store-mac.XXXXXXXX")"
make generate >/dev/null
sign=()
if ! security find-identity -v -p codesigning 2>/dev/null | grep -q "Apple Development"; then
    sign=(CODE_SIGN_IDENTITY=- CODE_SIGNING_ALLOWED=YES CODE_SIGNING_REQUIRED=YES CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM=)
fi
xcodebuild -project Pesto.xcodeproj -scheme Pesto -configuration Debug -destination 'platform=macOS' \
    -derivedDataPath .build/xcode ${sign[@]+"${sign[@]}"} -resultBundlePath "$work/result.xcresult" \
    -only-testing:PestoUITests/DocScreenshotTests/test_syncedShelf test >"$work/test.log" 2>&1 \
    || { grep -E "error:" "$work/test.log" | cut -c1-300 | sort -u >&2; echo "see $work/test.log" >&2; exit 1; }
xcrun xcresulttool export attachments --path "$work/result.xcresult" --output-path "$work/pictures" >/dev/null
python3 - "$work/pictures" "$file" <<'PY'
import json, pathlib, shutil, sys
source, output = map(pathlib.Path, sys.argv[1:])
for test in json.loads((source / "manifest.json").read_text()):
    for item in test["attachments"]:
        if item["suggestedHumanReadableName"].startswith("showcase-synced"):
            shutil.copyfile(source / item["exportedFileName"], output)
            sys.exit(print(output))
sys.exit("store-mac.sh: the test took no picture")
PY
