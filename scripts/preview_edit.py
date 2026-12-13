# SPDX-License-Identifier: MIT
import argparse
import json
import math
import pathlib
import subprocess


WEB_RATE = 60


def changes(raw, rate=4, threshold=2, limit=40):
    # A simulator may emit no frames during a hold. Sample by time before measuring changes.
    pixels = subprocess.check_output([
        "ffmpeg", "-v", "error", "-i", raw, "-t", str(limit), "-vf", f"fps={rate},scale=96:96",
        "-pix_fmt", "gray", "-f", "rawvideo", "-"
    ])
    size = 96 * 96
    frames = [pixels[i:i + size] for i in range(0, len(pixels), size)]
    return [index / rate for index, (a, b) in enumerate(zip(frames, frames[1:]))
            if sum(abs(x - y) for x, y in zip(a, b)) > size * threshold]


def timing(transitions):
    if len(transitions) < 3 or transitions[-1] - transitions[0] < 8:
        raise ValueError("Missing interaction or incomplete recording")
    start = max(0, transitions[0] - 1)
    duration = max(15.25, transitions[-1] - start + 2)
    if duration > 25:
        raise ValueError("Retake on a less busy simulator")
    return start, duration


def trip_timing(transitions):
    # XCTest can wait a minute for the context menu to report idle. Keep both sides of each hold.
    gaps = [(left + 1, right - 0.5) for left, right in zip(transitions, transitions[1:]) if right - left > 15]
    edited = [t - sum(end - start for start, end in gaps if end < t) for t in transitions]
    return (*timing(edited), gaps)


def has_motion_samples(times, samples=15, span=0.24):
    # Simulator timestamps are sparse during still holds.
    return any(0 < end - start <= span for start, end in zip(times, times[samples - 1:]))


def web_timing(transitions, source_duration, layout):
    if not transitions or transitions[-1][1] - transitions[0][0] < 2.5:
        raise ValueError("Missing interaction or incomplete web recording")
    phone = layout == "iphone"
    margins = [(1.5, 0.375, 0.375)] if phone else [(1, 0.5, 0.75), (1, 0.375, 0.5)]
    for first_lead, lead, hold in margins:
        segments = web_segments(transitions, source_duration, phone, first_lead, lead, hold)
        tail = 9 - sum(end - start for start, end in segments)
        if tail >= 0:
            return segments, tail
    raise ValueError("Web actions do not fit at their original speed. Retake on a less busy simulator.")


def web_segments(transitions, source_duration, phone, first_lead, lead, hold):
    segments = []
    first_end = transitions[0][1]
    for index, (start, end) in enumerate(transitions):
        start = max(0, start - (first_lead if index == 0 else lead))
        end = min(source_duration, end + (1.25 if phone and end - first_end < 0.6 else hold))
        if segments and start <= segments[-1][1]:
            segments[-1] = (segments[-1][0], end)
        else:
            segments.append((start, end))
    return segments


def web_dimensions(source_width, source_height, layout):
    divisor = math.gcd(source_width, source_height)
    unit_width, unit_height = source_width // divisor, source_height // divisor
    preferred_width = 900 if layout == "iphone" else 1440
    scale = max(1, min(divisor // 2, preferred_width // (unit_width * 2))) * 2
    return unit_width * scale, unit_height * scale


def web_cut(raw, output, layout, source_duration, orientation, width, height):
    timestamps = subprocess.check_output([
        "ffprobe", "-v", "error", "-select_streams", "v:0", "-show_entries",
        "frame=best_effort_timestamp_time", "-of", "csv=p=0", raw
    ], text=True)
    times = [float(line.split(",")[0]) for line in timestamps.splitlines() if line and line[0].isdigit()]
    if not has_motion_samples(times):
        raise SystemExit("The source lacks a 60 Hz burst. Keep the Store preview and retake for the web.")
    # Ignore the blinking insertion point when trimming gaps between keyboard actions.
    threshold = 1 if layout == "iphone" else 0.3
    transitions = [(time, time + 1 / WEB_RATE) for time in changes(raw, rate=WEB_RATE, threshold=threshold)]
    segments, tail = web_timing(transitions, source_duration, layout)
    frames = round((sum(end - start for start, end in segments) + tail) * WEB_RATE)
    inputs = "".join(f"[frame{index}]" for index in range(len(segments)))
    trims = []
    for index, (start, end) in enumerate(segments):
        trims.append(f"[frame{index}]trim=start_frame={round(start * WEB_RATE)}:"
                     f"end_frame={round(end * WEB_RATE)},setpts=PTS-STARTPTS[cut{index}]")
    cuts = "".join(f"[cut{index}]" for index in range(len(segments)))
    filter_graph = ";".join([
        f"[0:v]fps={WEB_RATE},split={len(segments)}{inputs}",
        *trims,
        f"{cuts}concat=n={len(segments)}:v=1:a=0,fps={WEB_RATE},{orientation}"
        f"scale={width}:{height}:flags=lanczos,setsar=1,tpad=stop_mode=clone:stop_duration={tail + 0.1}[video]",
    ])
    path = pathlib.Path(output)
    partial = raw + ".web.partial.mp4"
    poster = raw + ".web.poster.png"
    subprocess.run([
        "ffmpeg", "-v", "error", "-y", "-i", raw, "-filter_complex", filter_graph,
        "-map", "[video]", "-an", "-map_metadata", "-1", "-frames:v", str(frames), "-c:v", "libx264", "-pix_fmt", "yuv420p",
        "-preset", "slow", "-crf", "17", "-movflags", "+faststart", partial
    ], check=True)
    streams = json.loads(subprocess.check_output([
        "ffprobe", "-v", "error", "-show_streams", "-of", "json", partial
    ]))["streams"]
    if (len(streams) != 1 or streams[0]["avg_frame_rate"] != f"{WEB_RATE}/1"
            or int(streams[0]["nb_frames"]) != frames
            or (streams[0]["width"], streams[0]["height"]) != (width, height)):
        raise SystemExit("Unexpected web timing")
    if not has_motion_samples(changes(partial, rate=WEB_RATE, threshold=0.1), samples=10, span=0.17):
        raise SystemExit("The web export lacks a burst of changing decoded frames at 60 Hz")
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", partial, "-frames:v", "1", poster], check=True)
    subprocess.run(["cwebp", "-quiet", "-resize", "720", "0", "-q", "90", "-sharp_yuv", poster,
                    "-o", str(path.with_suffix(".webp"))], check=True)
    pathlib.Path(partial).replace(path)
    print(f"{path} ({width}×{height}, {frames / WEB_RATE:g} seconds, {WEB_RATE} fps) from {segments}")


def export(raw, output, layout, web=False, trip=False):
    width, height = (886, 1920) if layout == "iphone" else (1600, 1200)
    temporary_output = raw + ".partial.mp4"
    source = json.loads(subprocess.check_output(["ffprobe", "-v", "error", "-show_streams", "-show_format", "-of", "json", raw]))
    video = next(stream for stream in source["streams"] if stream["codec_type"] == "video")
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
        source_width, source_height = source_height, source_width
    if web:
        width, height = web_dimensions(source_width, source_height, layout)
        web_cut(raw, output, layout, float(video["duration"]), transpose, width, height)
        return
    cuts = ""
    if trip:
        start, target, gaps = trip_timing(changes(raw, rate=8, threshold=0.45, limit=310))
        if gaps:
            skip = "+".join(f"between(t,{a},{b})" for a, b in gaps)
            cuts = f"select='not({skip})',setpts=N/(30*TB),"
    else:
        start, target = timing(changes(raw))
    video_filter = (
        f"fps=30,trim=start={start},{cuts}setpts=PTS-STARTPTS,"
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
        and 15.25 <= float(video["duration"]) <= 25.05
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
    parser.add_argument("--web", action="store_true", help="Produce a silent 60 fps web cut and WebP poster")
    parser.add_argument("--trip", action="store_true", help="Trim long collection menu waits")
    export(**vars(parser.parse_args()))
