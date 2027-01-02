#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Records the Mac's scenes for the website's short videos, with sample clips and never the real clipboard:
# scripts/web-film.sh <light|dark> <folder> [test...]
# PESTO_WEB_WALLPAPER names a picture to stand behind the shelf in place of the green gradient.
# Quit Pesto first, and leave the keyboard and the pointer alone while it runs.
set -euo pipefail
source "$(dirname "$0")/lib-lock.sh"
take_locks heavy screen -- "$@"
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
case "${1:?light or dark}" in
    light|dark) export TEST_RUNNER_PESTO_MOVIE_APPEARANCE="$1" ;;
    *) echo "light or dark, not $1" >&2; exit 2 ;;
esac
[[ -z "${PESTO_WEB_WALLPAPER:-}" ]] || export TEST_RUNNER_PESTO_WEB_WALLPAPER="$PESTO_WEB_WALLPAPER"
output="${2:?a folder for the recordings}"
shift 2
if pgrep -f "^.*/Pesto[.]app/Contents/MacOS/Pesto( |$)" >/dev/null; then
    echo "Quit Pesto before recording." >&2
    exit 1
fi
# The backup scene shows this folder's path. The test cannot delete it, so it is cleared here.
backups="/Users/Shared/Pesto Backups"
if [[ -e "$backups" ]]; then
    echo "Move \"$backups\" away before recording." >&2
    exit 1
fi
mkdir -p "$output" .build
output="$(cd "$output" && pwd)"
work="$(mktemp -d "$PWD/.build/web-film.XXXXXXXX")"
xcrun swiftc -parse-as-library scripts/record-search.swift -o "$work/record"
make generate >"$work/generate.log"
signing=()
if [[ -n "${CI:-}" ]] || ! security find-identity -v -p codesigning 2>/dev/null | grep -q "Apple Development"; then
    signing=(CODE_SIGN_IDENTITY=- CODE_SIGNING_ALLOWED=YES CODE_SIGNING_REQUIRED=YES CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM=)
fi
only=()
for name in "${@:-}"; do only+=("-only-testing:PestoUITests/WebFilmTests${name:+/$name}"); done
touch "$work/test.log"
PESTO_RECORDING_BUNDLE_ID=net.copypesto.pesto python3 scripts/film_camera.py "$work/test.log" "$output" web-film "$work/record" &
camera=$!
tidy() {
    kill "$camera" 2>/dev/null || true
    rm -f "${backups:?}"/*"(uitest"*.pestobackup
    [[ ! -d "$backups" ]] || rmdir "$backups"
}
trap tidy EXIT
status=0
TEST_RUNNER_PESTO_WEB_FILM=1 xcodebuild -project Pesto.xcodeproj -scheme Pesto -configuration Debug \
    -destination 'platform=macOS,arch=arm64' -derivedDataPath .build/xcode ${signing[@]+"${signing[@]}"} \
    -resultBundlePath "$work/result.xcresult" "${only[@]}" test >>"$work/test.log" 2>&1 || status=$?
grep -E "error:|Test Case .*(passed|failed|skipped)" "$work/test.log" | cut -c1-300 | sort -u || true
ls "$output"
echo "$work"
exit "$status"
