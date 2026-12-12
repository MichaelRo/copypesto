# SPDX-License-Identifier: MIT
import math
import pathlib
import re
import subprocess
import sys


def tap_moment(values):
    for frame in range(105, 241):
        if min(values[frame:frame + 10], default=0) > 2:
            return frame
    raise ValueError("No keyboard transition in the expected recording window.")


def tap_target(log, width, height):
    marker = re.search(r"Keyboard movie ready (\d+) (\d+)", log)
    if not marker:
        raise ValueError("Missing Pesto Keyboard card position.")
    x, y = map(int, marker.groups())
    if not (0 < x < 1000 and 400 < y < 1000):
        raise ValueError("Expected a card within the keyboard.")
    return round(width * x / 1000), round(height * y / 1000)


def pulse(t):
    a = max(0, min(1, (t + 0.65) / 0.36, -t / 0.09))
    return a * a * (3 - 2 * a)


def cue(frame, size):
    t = frame / 60
    opacity = pulse(t)
    radius = size * (0.23 - 0.05 * math.exp(-((t + 0.09) / 0.085) ** 2))
    outer = size * 0.024
    inner = size * 0.032
    for y in range(size):
        for x in range(size):
            distance = math.hypot(x + 0.5 - size / 2, y + 0.5 - size / 2) - radius
            if distance > outer:
                yield bytes((0, 0, 0, 0))
            elif distance > 0:
                yield bytes((10, 47, 28, round(160 * opacity)))
            elif distance > -inner:
                yield bytes((255, 255, 255, round(255 * opacity)))
            else:
                yield bytes((24, 186, 106, round(137 * opacity)))


def edit(movie, width):
    height = {880: 1912, 1080: 1440}[width]
    x, y = tap_target(movie.with_suffix(".log").read_text(errors="replace"), width, height)
    raw = subprocess.check_output([
        "ffmpeg", "-v", "error", "-i", str(movie), "-vf", "fps=60,scale=96:96",
        "-pix_fmt", "gray", "-f", "rawvideo", "-"
    ])
    size = 96 * 96
    patches = [raw[i + 96 * 65:i + size] for i in range(0, len(raw), size)]
    values = [sum(abs(a - b) for a, b in zip(patches[60], patch)) / len(patch) for patch in patches]
    tap = tap_moment(values)
    side = 128 if width == 880 else 92
    overlay = b"".join(b"".join(cue(frame, side)) for frame in range(-40, 1))
    subprocess.run([
        "ffmpeg", "-v", "error", "-y", "-i", str(movie), "-f", "rawvideo",
        "-video_size", f"{side}x{side}", "-pixel_format", "rgba", "-framerate", "60", "-i", "-",
        "-filter_complex", f"[0:v]fps=60,scale={width}:{height}:flags=lanczos[base];"
        f"[1:v]setpts=PTS+{tap-40}[cue];[base][cue]overlay={x-side//2}:{y-side//2}:eof_action=pass",
        "-frames:v", "300", "-c:v", "libx264", "-pix_fmt", "yuv420p", "-crf", "14",
        "-an", "-movflags", "+faststart", str(movie.with_suffix(".mp4"))
    ], input=overlay, check=True)


if __name__ == "__main__":
    edit(pathlib.Path(sys.argv[1]), int(sys.argv[2]))
