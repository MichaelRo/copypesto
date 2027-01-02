#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
set -euo pipefail
source "$(dirname "$0")/lib-lock.sh"
take_locks heavy screen -- "$@"
cd "$(dirname "$0")/.."
case "${PESTO_MOVIE_APPEARANCE:-light}" in
    light|dark) export TEST_RUNNER_PESTO_MOVIE_APPEARANCE="${PESTO_MOVIE_APPEARANCE:-light}" ;;
    *) echo "Choose light or dark" >&2; exit 2 ;;
esac
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
suite=FeatureMovieTests
case "${1:-}" in
    stacks) test_name=test_whenThreeClipsBecomeAStack_thenEachClipIsMadeReadyInOrder ;;
    fill-in) test_name=test_whenOrderReplyFieldsAreFilled_thenTheRenderedReplyIsPasted ;;
    sync)
        suite=SyncMovieTests
        test_name=test_whenAnotherLibrarySendsAClip_thenItArrivesAndPastes
        swift build --product SyncPeerTool
        TEST_RUNNER_PESTO_MOVIE_PEER="$(swift build --show-bin-path)/SyncPeerTool"
        export TEST_RUNNER_PESTO_MOVIE_PEER
        ;;
    *) echo "Usage: $0 {stacks|fill-in|sync}" >&2; exit 2 ;;
esac
if pgrep -f "^.*/Pesto[.]app/Contents/MacOS/Pesto( |$)" >/dev/null; then
    echo "Quit Pesto before recording." >&2
    exit 1
fi
make generate
mkdir -p .build/motion
take=$(mktemp -d "$PWD/.build/motion/$1.XXXXXXXX")
xcrun swiftc -parse-as-library scripts/record-search.swift -o .build/motion/record-search
echo "Recording in $take"
export TEST_RUNNER_PESTO_FEATURE_MOVIE=1
TEST_SIGN_ARGS=()
if [[ -n "${CI:-}" ]] || ! security find-identity -v -p codesigning 2>/dev/null | grep -q "Apple Development"; then
    TEST_SIGN_ARGS=(CODE_SIGN_IDENTITY=- CODE_SIGNING_ALLOWED=YES CODE_SIGNING_REQUIRED=YES CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM=)
fi
xcodebuild -project Pesto.xcodeproj -scheme Pesto -configuration Debug -destination 'platform=macOS,arch=arm64' \
    -derivedDataPath .build/xcode ${TEST_SIGN_ARGS[@]+"${TEST_SIGN_ARGS[@]}"} \
    "-only-testing:PestoUITests/$suite/$test_name" test \
    >"$take/build.log" 2>&1 &
runner=$!
trap 'kill "$runner" 2>/dev/null || true' EXIT
until grep -q 'Recording region ' "$take/build.log"; do
    if ! kill -0 "$runner" 2>/dev/null || (( SECONDS > 600 )); then
        tail -35 "$take/build.log"
        exit 1
    fi
    sleep 0.1
done
region=$(sed -nE 's/.*Recording region ([0-9,]+).*/\1/p' "$take/build.log" | head -1)
[[ "$region" =~ ^[0-9]+,[0-9]+,[0-9]+,[0-9]+$ ]] || exit 1
PESTO_RECORDING_BUNDLE_ID=net.copypesto.pesto .build/motion/record-search "$region" "$take/raw.mov"
trap - EXIT
wait "$runner" || { tail -35 "$take/build.log"; exit 1; }
git rev-parse HEAD > "$take/SOURCE"
scripts/edit-feature-movie.sh "$1" "$take"
