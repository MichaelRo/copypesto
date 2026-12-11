#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
for tool in ffmpeg ffprobe xcodegen cwebp; do command -v "$tool" >/dev/null || { echo "Missing $tool" >&2; exit 1; }; done
if pgrep -f "^.*/Pesto[.]app/Contents/MacOS/Pesto( |$)" >/dev/null; then
    echo "Quit Pesto before recording." >&2
    exit 1
fi
make generate
mkdir -p .build/motion
take=$(mktemp -d "$PWD/.build/motion/search.XXXXXXXX")
echo "Recording in $take"
export TEST_RUNNER_PESTO_SEARCH_MOVIE=1
xcodebuild -project Pesto.xcodeproj -scheme Pesto -configuration Debug -destination 'platform=macOS' \
    -derivedDataPath .build/xcode CODE_SIGN_IDENTITY=- CODE_SIGNING_ALLOWED=YES CODE_SIGNING_REQUIRED=YES \
    CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= -only-testing:PestoUITests/SearchMovieTests test >"$take/build.log" 2>&1 &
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
screencapture -x -v -V10 -R"$region" "$take/raw.mov" &
recorder=$!
wait "$recorder"
trap - EXIT
wait "$runner" || { tail -30 "$take/build.log"; exit 1; }
cd "$take"
ffmpeg -v error -i raw.mov -vf 'crop=1280:720:0:12,fps=30' -frames:v 270 -an -map_metadata -1 \
    -c:v libx264 -preset slow -crf 14 -pix_fmt yuv420p -movflags +faststart search.mp4
ffmpeg -v error -ss 6 -i raw.mov -vf "crop=1280:720:0:12" -frames:v 1 poster.png
cwebp -quiet -q 95 -m 6 -sharp_yuv poster.png -o search.webp
ffprobe -v error -show_entries stream=width,height,nb_frames,codec_name -of json search.mp4 > streams.json
python3 - <<'PY'
import json
import pathlib
import subprocess
streams = json.loads(pathlib.Path("streams.json").read_text())["streams"]
if len(streams) != 1 or streams[0] != dict(codec_name="h264", width=1280, height=720, nb_frames="270"):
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
