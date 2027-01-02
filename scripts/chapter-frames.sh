#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
set -euo pipefail
source "$(dirname "$0")/lib-lock.sh"
take_locks heavy screen -- "$@"
cd "$(dirname "$0")/.."
if pgrep -f "^.*/Pesto[.]app/Contents/MacOS/Pesto( |$)" >/dev/null; then
    echo "Quit Pesto before recording." >&2
    exit 1
fi
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
make generate
mkdir -p .build/chapters
take=$(mktemp -d "$PWD/.build/chapters/take.XXXXXXXX")
export TEST_RUNNER_PESTO_CHAPTER_FRAMES=1
TEST_SIGN_ARGS=()
if [[ -n "${CI:-}" ]] || ! security find-identity -v -p codesigning 2>/dev/null | grep -q "Apple Development"; then
    TEST_SIGN_ARGS=(CODE_SIGN_IDENTITY=- CODE_SIGNING_ALLOWED=YES CODE_SIGNING_REQUIRED=YES CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM=)
fi
for mode in light dark; do
    export TEST_RUNNER_PESTO_MOVIE_APPEARANCE="$mode"
    mkdir -p "$take/$mode"
    xcodebuild -project Pesto.xcodeproj -scheme Pesto -configuration Debug -destination 'platform=macOS,arch=arm64' \
        -derivedDataPath .build/xcode ${TEST_SIGN_ARGS[@]+"${TEST_SIGN_ARGS[@]}"} \
        -resultBundlePath "$take/$mode.xcresult" -only-testing:PestoUITests/ChapterFramesTests test
    xcrun xcresulttool export attachments --path "$take/$mode.xcresult" --output-path "$take/$mode"
done
git rev-parse HEAD > "$take/SOURCE"
echo "Chapter frames in $take"
