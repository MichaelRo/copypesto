#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
set -euo pipefail

if [[ $# -ne 2 || ! -f "$2/raw.mov" ]]; then
    echo "Usage: $0 {stacks|fill-in|sync} <take directory containing raw.mov>" >&2
    exit 2
fi

case "$1" in
    stacks)
        name=paste-stacks
        opening='trim=start=0.60:end=4.15,setpts=PTS-STARTPTS,crop=1328:748:0:1150,scale=1280:720'
        hud_trim='trim=start=4.15:end=9.55,setpts=PTS-STARTPTS'
        filter="[0:v]fps=60,split=3[a][b][c];[a]${opening}[first];[b]${hud_trim},crop=1012:250:2012:128,vflip[head];[c]${hud_trim},crop=1012:470:2012:0[tail];[head][tail]vstack,pad=1280:720:0:0,fillborders=right=268:mode=smear[second]"
        poster_time=3.98
        poster_crop='crop=1328:748:0:1150,scale=1280:720'
        ;;
    fill-in)
        name=snippet-fill-in
        filter='[0:v]fps=60,tpad=stop_mode=clone:stop_duration=1,split[a][b];[a]trim=start=1.05:end=2.65,setpts=PTS-STARTPTS,crop=1280:720:0:1176[first];[b]trim=start=2.65:end=7.25,setpts=PTS-STARTPTS,crop=1280:720:1212:578[second]'
        poster_time=5.6
        poster_crop='crop=1280:720:1212:578'
        ;;
    sync)
        name=arrival
        filter='[0:v]fps=60,trim=start=1:end=7,setpts=PTS-STARTPTS,crop=1280:720:0:1176[out]'
        poster_time=5.8
        poster_crop='crop=1280:720:0:1176'
        ;;
    *)
        echo "Usage: $0 {stacks|fill-in|sync} <take directory containing raw.mov>" >&2
        exit 2
        ;;
esac

if [[ "$1" != sync ]]; then
    filter+=";[first][second]concat=n=2:v=1:a=0[out]"
fi
cd "$2"
python3 - <<'PYTHON'
import json
import subprocess
probe = json.loads(subprocess.check_output(["ffprobe", "-v", "error", "-select_streams", "v:0",
    "-show_entries", "stream=width,height:frame=best_effort_timestamp_time", "-of", "json", "raw.mov"]))
if probe["streams"][0] != {"width": 3024, "height": 1898}:
    raise SystemExit("Keep the original. Reframe these crops for the new display before exporting.")
times = [float(f["best_effort_timestamp_time"]) for f in probe["frames"]]
if not any(0 < end - start <= 0.24 for start, end in zip(times, times[14:])):
    raise SystemExit("No 60 Hz burst in the original. Check display refresh and retake.")
PYTHON
poster=$(mktemp "${TMPDIR:-/tmp}/pesto-feature-poster.XXXXXXXX")
trap 'rm -f "$poster"' EXIT
ffmpeg -v error -y -i raw.mov -filter_complex_threads 4 \
    -filter_complex "$filter" -map '[out]' -an -map_metadata -1 \
    -c:v libx264 -preset slow -crf 14 -pix_fmt yuv420p -movflags +faststart "$name.mp4"
ffmpeg -v error -y -ss "$poster_time" -i raw.mov -vf "$poster_crop" -frames:v 1 \
    -f image2 -c:v png -update 1 "$poster"
cwebp -quiet -q 95 -m 6 -sharp_yuv "$poster" -o "$name.webp"
python3 - "$name" <<'PYTHON'
import json
import subprocess
import sys
name = sys.argv[1]
frames = {"paste-stacks": 537, "snippet-fill-in": 372, "arrival": 360}[name]
streams = json.loads(subprocess.check_output(["ffprobe", "-v", "error", "-show_entries",
    "stream=width,height,nb_frames,codec_name,avg_frame_rate", "-of", "json", name + ".mp4"]))["streams"]
if streams != [dict(codec_name="h264", width=1280, height=720, nb_frames=str(frames), avg_frame_rate="60/1")]:
    raise SystemExit("Unexpected stream, size, rate or duration. Review the original before retaking.")
# Catch shifted cuts, a missing HUD, late sync or a form that never closed.
pixels = subprocess.check_output(["ffmpeg", "-v", "error", "-i", name + ".mp4",
    "-vf", "fps=4,scale=160:90", "-pix_fmt", "gray", "-f", "rawvideo", "-"])
samples = [pixels[i:i+14400] for i in range(0, len(pixels), 14400)]
checks = {
    "paste-stacks": [(1, 11, 3), (11, 17, 8), (19, 26, 0.12), (26, -1, 0.25)],
    "snippet-fill-in": [(1, 8, 7), (8, 19, 0.6), (19, -1, 2)],
    "arrival": [(7, 16, 3)],
}
for start, end, minimum in checks[name]:
    difference = sum(abs(a-b) for a,b in zip(samples[start], samples[end])) / 14400
    if difference < minimum:
        raise SystemExit(f"Missed transition near samples {start} to {end}. Check timing and crops.")
PYTHON
echo "Review $PWD/$name.mp4 and the poster against the chapter timings before publishing."
