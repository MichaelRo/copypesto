# SPDX-License-Identifier: MIT
import argparse
import json
import pathlib
import subprocess


def changes(raw):
    # A simulator may emit no frames during a hold. Sample by time before measuring changes.
    pixels = subprocess.check_output([
        "ffmpeg", "-v", "error", "-i", raw, "-t", "40", "-vf", "fps=4,scale=96:96",
        "-pix_fmt", "gray", "-f", "rawvideo", "-"
    ])
    size = 96 * 96
    frames = [pixels[i:i + size] for i in range(0, len(pixels), size)]
    return [index / 4 for index, (a, b) in enumerate(zip(frames, frames[1:]))
            if sum(abs(x - y) for x, y in zip(a, b)) > size * 2]


def timing(transitions):
    if len(transitions) < 3 or transitions[-1] - transitions[0] < 8:
        raise ValueError("Missing interaction or incomplete recording")
    start = max(0, transitions[0] - 2)
    duration = max(16, transitions[-1] - start + 3)
    if duration > 25:
        raise ValueError("Retake on a less busy simulator")
    return start, duration


def export(raw, output, layout):
    width, height = (886, 1920) if layout == "iphone" else (1600, 1200)
    temporary_output = raw + ".partial.mp4"
    source = json.loads(subprocess.check_output(["ffprobe", "-v", "error", "-show_streams", "-show_format", "-of", "json", raw]))
    video = next(stream for stream in source["streams"] if stream["codec_type"] == "video")
    start, target = timing(changes(raw))
    rotation = next((data.get("rotation", 0) for data in video.get("side_data_list", [])), 0)
    source_width, source_height = video["width"], video["height"]
    if rotation % 180:
        source_width, source_height = source_height, source_width
    transpose = ""
    if (source_width > source_height) != (width > height):
        if width < height:
            raise SystemExit("Expected a portrait simulator recording.")
        # The iPad test rotates the device to landscapeLeft. CoreSimulator records the native portrait display.
        transpose = "transpose=cclock,"
    video_filter = (
        f"fps=30,trim=start={start},setpts=PTS-STARTPTS,"
        f"{transpose}scale={width}:{height}:flags=lanczos:force_original_aspect_ratio=increase"
        f",crop={width}:{height},setsar=1,tpad=stop_mode=clone:stop_duration={target:.3f}"
    )
    subprocess.run([
        "ffmpeg", "-loglevel", "error", "-y", "-i", raw,
        "-f", "lavfi", "-i", "anullsrc=r=48000:cl=stereo", "-vf", video_filter,
        "-t", f"{target:.3f}", "-map", "0:v:0", "-map", "1:a:0", "-c:v", "libx264",
        "-preset", "slow", "-profile:v", "high", "-level:v", "4.0",
        "-b:v", "10.5M", "-maxrate", "10.5M", "-bufsize", "10.5M",
        "-x264-params", "filler=1", "-pix_fmt", "yuv420p",
        "-color_primaries", "bt709", "-color_trc", "bt709", "-colorspace", "bt709",
        "-c:a", "aac_at", "-aac_at_mode", "cbr", "-b:a", "256k", "-movflags", "+faststart", temporary_output,
    ], check=True)
    probe = json.loads(subprocess.check_output([
        "ffprobe", "-v", "error", "-show_streams", "-show_format", "-of", "json", temporary_output,
    ]))
    video, audio = probe["streams"]
    if not (
        (video["width"], video["height"]) == (width, height)
        and video["codec_name"] == "h264" and video["profile"] == "High" and video["level"] == 40
        and video["avg_frame_rate"] == "30/1" and 10_000_000 <= int(video["bit_rate"]) <= 12_000_000
        and audio["codec_name"] == "aac" and audio["channels"] == 2 and audio["sample_rate"] == "48000"
        and 16 <= float(video["duration"]) <= 25.05
        and 245000 <= int(audio["bit_rate"]) <= 265000
        and int(probe["format"]["size"]) < 500000000
        and abs(float(video["duration"]) - float(audio["duration"])) < 0.05
    ):
        raise SystemExit(f"Unexpected preview encoding for {output}")
    poster = 5 if layout == "iphone" else 1
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-ss", str(poster), "-i", temporary_output,
                    "-frames:v", "1", raw + ".poster.png"], check=True)
    pathlib.Path(temporary_output).replace(output)
    pathlib.Path(raw + ".poster.png").replace(pathlib.Path(output).with_suffix(".png"))
    print(f"{output} ({width}×{height}, {probe['format']['duration']} seconds)")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="Finish a Pesto simulator take at its native speed.")
    parser.add_argument("raw")
    parser.add_argument("output")
    parser.add_argument("layout", choices=["iphone", "ipad"])
    export(**vars(parser.parse_args()))
