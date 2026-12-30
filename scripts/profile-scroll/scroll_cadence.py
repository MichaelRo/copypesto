#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""How smoothly the shelf scrolled, from the gaps between its scroll updates (no profiler needed).

    scroll_cadence.py <perf-timeline.tsv> [--where [--input <scroll helper output>]]

Only frames after the shelf the bench opened count (`frames_after_open`). While the shelf scrolls, SwiftUI reports a new
offset once per frame it produces, and the app writes a `scrollFrame` event for each. A gap well above the display's
frame time is a frame that was late: the main thread was busy. When `--input` provides the scroll helper's `pause`
windows, only gaps overlapping a real inter-sweep pause are excluded so real mid-sweep hangs >= 350 ms are never hidden.
Without `--input`, gaps over `SWEEP_PAUSE_MS` are treated as pauses between sweeps.
"""
import argparse
import re
import statistics
import sys

# Fallback pause threshold when `--input` is omitted; the scroll helper pauses 400 ms between sweeps.
SWEEP_PAUSE_MS = 350


def sweep_pauses(path):
    """Returns `(start_ms, end_ms)` inter-sweep pause windows recorded by `scroll.swift`."""
    pauses = []
    with open(path) as handle:
        for line in handle:
            match = re.match(r"pause (\d+) (\d+) (\d+)$", line.strip())
            if match:
                pauses.append((int(match.group(2)) / 1e6, int(match.group(3)) / 1e6))
    return pauses


def is_sweep_pause(before, after, pauses=None):
    gap = after - before
    if pauses is not None:
        # Exclude only gaps that actually span a recorded helper pause window (with 40 ms slack for event delivery).
        # An empty list (e.g. `--deep` mode) still disables the 350 ms fallback so real hangs are never dropped.
        return any(before <= (start + 40.0) and after >= (end - 40.0) for start, end in pauses)
    return gap >= SWEEP_PAUSE_MS


def gaps(path, pauses=None, min_start=None):
    times = [start for start, _, _ in frames_after_open(events(path))]
    if min_start is not None:
        times = [t for t in times if t >= min_start]
    return [b - a for a, b in zip(times, times[1:]) if not is_sweep_pause(a, b, pauses)], len(times)


def summarise(values, frames):
    if not values:
        return {"frames": frames, "p50": 0, "p95": 0, "max": 0, "over17": 0, "over33": 0}
    ordered = sorted(values)
    return {
        "frames": frames,
        "p50": round(statistics.median(ordered), 1),
        "p95": round(ordered[min(len(ordered) - 1, int(0.95 * len(ordered)))], 1),
        "max": round(ordered[-1], 1),
        "over17": round(100 * sum(v > 16.7 for v in ordered) / len(ordered), 1),
        "over33": round(100 * sum(v > 33.3 for v in ordered) / len(ordered), 1),
    }


def events(path):
    rows = []
    with open(path) as handle:
        for line in handle:
            parts = line.rstrip("\n").split("\t")
            if len(parts) == 4:
                try:
                    rows.append((int(parts[2]) / 1e6, int(parts[3]) / 1e6, parts[1]))
                except ValueError:
                    continue
    rows.sort()
    return rows


def opened_at(rows):
    """When the bench opened the shelf (the last `overlayShow`), or None in a timeline without one."""
    shows = [start for start, _, name in rows if name == "overlayShow"]
    return shows[-1] if shows else None


def frames_after_open(rows):
    """The shelf's frames from the moment the bench opened it. `ShelfPrewarm` lays the hidden shelf out five seconds
    after launch, and those frames (the first two are about 130 ms apart, cold card bodies) are never on screen."""
    opened = opened_at(rows)
    if opened is None and any(name.startswith("scrollFrame(") for _, _, name in rows):
        print(
            "scroll_cadence: no overlayShow in the timeline, so every frame counts, the hidden shelf's too",
            file=sys.stderr,
        )
    return [(start, end, name) for start, end, name in rows
            if name.startswith("scrollFrame(") and (opened is None or start >= opened)]


def body_totals(name):
    match = re.search(r"cards=(\d+) bodyUs=(\d+)", name)
    return (int(match.group(1)), int(match.group(2))) if match else None


def sweep_starts(path):
    starts = []
    with open(path) as handle:
        for line in handle:
            match = re.match(r"sweep (\d+) (\d+)$", line.strip())
            if match:
                starts.append(int(match.group(2)) / 1e6)
    return starts


def where(path, top=3, inputs=None, pauses=None):
    """The longest gaps, each with its place in the run and what happened inside it."""
    rows = events(path)
    min_start = inputs[0] if inputs else None
    frames = [
        (t, body_totals(name))
        for t, _, name in frames_after_open(rows)
        if min_start is None or t >= min_start
    ]
    opened = opened_at(rows)
    sweep, index, placed = 0, 0, []
    for (before, totals_before), (after, totals_after) in zip(frames, frames[1:]):
        gap = after - before
        if is_sweep_pause(before, after, pauses):
            sweep, index = sweep + 1, 0
            continue
        if inputs and pauses == []:
            active_sweep = max(0, sum(1 for start in inputs if start <= before) - 1)
            if active_sweep != sweep:
                sweep, index = active_sweep, 0
        index += 1
        built = None
        if totals_before and totals_after:
            built = (totals_after[0] - totals_before[0], round((totals_after[1] - totals_before[1]) / 1000, 1))
        inside = [name for start, _, name in rows
                  if before < start <= after and not name.startswith(("scrollFrame(", "shelfScroll("))]
        placed.append({"gap": round(gap, 1), "at": round(before - opened, 1) if opened is not None else None,
                       "sweep": sweep, "frame": index, "built": built, "inside": inside, "start": before})
    placed.sort(key=lambda row: -row["gap"])
    chosen = placed[:top]
    if inputs:
        for row in chosen:
            earlier = [start for start in inputs if start <= row["start"]]
            row["sinceInput"] = round(row["start"] - earlier[-1], 1) if earlier else None
    return chosen


def quartiles(values):
    """Splits time-ordered frame gaps into four equal quartiles to detect smoothness degradation over distance."""
    if len(values) < 16:
        return []
    q = len(values) // 4
    out = []
    for idx in range(4):
        seg = values[idx * q : (idx + 1) * q if idx < 3 else len(values)]
        summary = summarise(seg, len(seg))
        summary["quartile"] = idx + 1
        out.append(summary)
    return out


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="How smoothly the shelf scrolled, from its perf timeline.")
    parser.add_argument("timeline")
    parser.add_argument("--where", action="store_true", help="list the three longest gaps and what was inside them")
    parser.add_argument("--quartiles", action="store_true", help="print time-ordered Q1..Q4 cadence breakdown")
    parser.add_argument(
        "--require-quartiles",
        action="store_true",
        help="exit non-zero if fewer than 16 frame gaps were recorded (fails closed on empty/stalled runs)",
    )
    parser.add_argument("--input", help="the scroll helper's output (its sweep start and pause times)")
    options = parser.parse_args()
    pauses = sweep_pauses(options.input) if options.input else None
    inputs = sweep_starts(options.input) if options.input else None
    min_start = inputs[0] if inputs else None
    values, frames = gaps(options.timeline, pauses=pauses, min_start=min_start)
    row = summarise(values, frames)
    print(
        f"frames {row['frames']}  gap p50 {row['p50']} p95 {row['p95']} max {row['max']} ms  "
        f"over 16.7 ms {row['over17']}%  over 33 ms {row['over33']}%"
    )
    q_rows = quartiles(values) if (options.quartiles or options.require_quartiles) else []
    if options.quartiles and q_rows:
        print(
            "quartiles (time-ordered): "
            + " | ".join(
                f"Q{q['quartile']}(p50={q['p50']} p95={q['p95']} max={q['max']}ms >17={q['over17']}% >33={q['over33']}%)"
                for q in q_rows
            )
        )
    if options.where:
        for late in where(options.timeline, inputs=inputs, pauses=pauses):
            print(
                f"  gap {late['gap']} ms at {late['at']} ms after open, sweep {late['sweep']} frame {late['frame']}, "
                f"cards built {late['built']}, since sweep input {late.get('sinceInput')} ms, inside: {late['inside']}"
            )
    if options.require_quartiles and not q_rows:
        raise SystemExit(f"scroll_cadence: expected >= 16 frame gaps for quartiles, got {len(values)}")
