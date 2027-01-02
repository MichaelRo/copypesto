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
for tool in ffmpeg ffprobe xcodegen cwebp; do command -v "$tool" >/dev/null || { echo "Missing $tool" >&2; exit 1; }; done
if pgrep -f "^.*/Pesto[.]app/Contents/MacOS/Pesto( |$)" >/dev/null; then
    echo "Quit Pesto before recording." >&2
    exit 1
fi
make generate
mkdir -p .build/motion
take=$(mktemp -d "$PWD/.build/motion/search.XXXXXXXX")
xcrun swiftc -parse-as-library scripts/record-search.swift -o .build/motion/record-search
echo "Recording in $take"
export TEST_RUNNER_PESTO_SEARCH_MOVIE=1
TEST_SIGN_ARGS=()
if [[ -n "${CI:-}" ]] || ! security find-identity -v -p codesigning 2>/dev/null | grep -q "Apple Development"; then
    TEST_SIGN_ARGS=(CODE_SIGN_IDENTITY=- CODE_SIGNING_ALLOWED=YES CODE_SIGNING_REQUIRED=YES CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM=)
fi
xcodebuild -project Pesto.xcodeproj -scheme Pesto -configuration Debug -destination 'platform=macOS' \
    -derivedDataPath .build/xcode ${TEST_SIGN_ARGS[@]+"${TEST_SIGN_ARGS[@]}"} \
    -only-testing:PestoUITests/SearchMovieTests test >"$take/build.log" 2>&1 &
runner=$!
trap 'kill "$runner" 2>/dev/null || true' EXIT
until grep -q 'Recording region ' "$take/build.log"; do
    if ! kill -0 "$runner" 2>/dev/null || (( SECONDS > 600 )); then
        tail -30 "$take/build.log"
        exit 1
    fi
    sleep 0.1
done
region=$(sed -nE 's/.*Recording region ([0-9,]+).*/\1/p' "$take/build.log" | head -1)
[[ "$region" =~ ^[0-9]+,[0-9]+,652,366$ ]] || exit 1
PESTO_RECORDING_BUNDLE_ID=net.copypesto.pesto .build/motion/record-search "$region" "$take/raw.mov"
trap - EXIT
wait "$runner" || { tail -30 "$take/build.log"; exit 1; }
cd "$take"
ffmpeg -v error -i raw.mov -vf 'crop=1280:720:0:12,fps=60' -frames:v 540 -an -map_metadata -1 \
    -c:v libx264 -preset slow -crf 14 -pix_fmt yuv420p -movflags +faststart search.mp4
ffmpeg -v error -ss 6 -i raw.mov -vf "crop=1280:720:0:12" -frames:v 1 poster.png
cwebp -quiet -q 95 -m 6 -sharp_yuv poster.png -o search.webp
ffprobe -v error -show_entries stream=width,height,nb_frames,codec_name,avg_frame_rate -of json search.mp4 > streams.json
python3 - <<'PY'
import json
import pathlib
import subprocess
timestamps = subprocess.check_output(["ffprobe", "-v", "error", "-select_streams", "v:0",
    "-show_entries", "frame=best_effort_timestamp_time", "-of", "csv=p=0", "raw.mov"], text=True)
times = [float(line.split(",")[0]) for line in timestamps.splitlines() if line and line[0].isdigit()]
if not any(0 < last - first <= 0.24 for first, last in zip(times, times[14:])):
    raise SystemExit("No 60 Hz burst in the original. Check display refresh and retake.")
streams = json.loads(pathlib.Path("streams.json").read_text())["streams"]
if len(streams) != 1 or streams[0] != dict(codec_name="h264", width=1280, height=720, nb_frames="540", avg_frame_rate="60/1"):
    raise SystemExit("Expected nine seconds of silent Retina footage.")
def frame(at):
    return subprocess.check_output(["ffmpeg", "-v", "error", "-ss", at, "-i", "search.mp4",
                                    "-frames:v", "1", "-vf", "scale=160:90", "-pix_fmt", "gray", "-f", "rawvideo", "-"])
first, result, end = map(frame, ("0.5", "6", "8.9"))
def distance(a, b):
    return sum(abs(x-y) for x, y in zip(a, b)) / len(a)
if distance(first, end) > 3 or distance(first, result) < 10:
    raise SystemExit("Check the loop seam and result frame before retaking.")
PY
git rev-parse HEAD > SOURCE
echo "Review $take/search.mp4 and $take/search.webp before publishing."
