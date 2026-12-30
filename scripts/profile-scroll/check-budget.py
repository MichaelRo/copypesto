#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Fails when a scroll benchmark shows far more hitches, worse Pesto p95 frame lifetime, or a longer single hitch
than the recorded budgets (docs/perf/budgets-2026-10.md, AGENTS.md).

Reads the output of scripts/profile-scroll.sh on stdin. A single run varies a lot (docs/perf/scroll-2026-10.md), so the
hitch-count limit is a multiple of the baseline with a floor, while Pesto-filtered p95 frame lifetime and worst single
hitch gate directly on AGENTS.md budgets (p95 <= 33.3 ms, worst hitch <= 100 ms unless overridden via env).

    check-budget.py <mixed|large|pictures|realistic>
"""
import os
import re
import sys

# seed: (baseline hitches, baseline hitch time in ms). Measured on 2026-10-22 with a scroll helper that really moves the
# shelf (5,700 points of travel): mixed 29 to 39 hitches and 475 to 808 ms, large 25 to 33 hitches and 375 to 492 ms,
# on the code of 2026-10-02 as well as today's, so nothing regressed. pictures (300 large pictures only): 39 hitches and
# 575 to 592 ms with the 48 MB thumbnail cache and with the old 96 MB one (2026-10-23), so the smaller cache costs
# nothing. The earlier baselines (6 / 50 and 3 / 25) came from a helper whose events the shelf ignored (P-06), so they
# measured a shelf that was not scrolling.
BASELINE = {"mixed": (35, 600), "large": (30, 430), "pictures": (39, 580)}
FACTOR = 2
FLOOR_HITCHES = 20
FLOOR_MS = 200
DEFAULT_MAX_P95_MS = float(os.environ.get("MAX_P95_MS", "33.3"))
DEFAULT_MAX_WORST_HITCH_MS = float(os.environ.get("MAX_WORST_HITCH_MS", "100.0"))


def limits(seed):
    hitches, ms = BASELINE[seed]
    return max(hitches * FACTOR, FLOOR_HITCHES), max(ms * FACTOR, FLOOR_MS)


def parse(text):
    match = re.search(r"pesto hitches: (\d+) total ms (\d+)(?: worst (\d+(?:\.\d+)?) ms)?", text)
    if not match:
        raise SystemExit("check-budget: no 'pesto hitches' line in the benchmark output")
    hitches = int(match.group(1))
    total_ms = int(match.group(2))
    worst_ms = float(match.group(3)) if match.group(3) is not None else None
    p95_match = re.search(
        r"frame lifetime ms \(Pesto, n=\d+\): median \d+(?:\.\d+)? p95 (\d+(?:\.\d+)?) max \d+(?:\.\d+)?",
        text,
    )
    scope = "Pesto" if p95_match else None
    if not p95_match:
        p95_match = re.search(
            r"frame lifetime ms \(display, n=\d+\): median \d+(?:\.\d+)? p95 (\d+(?:\.\d+)?) max \d+(?:\.\d+)?",
            text,
        )
        if p95_match:
            scope = "display"
    pesto_p95_ms = float(p95_match.group(1)) if p95_match else None
    return hitches, total_ms, worst_ms, pesto_p95_ms, scope


def evaluate(seed, text, max_p95_ms=DEFAULT_MAX_P95_MS, max_worst_ms=DEFAULT_MAX_WORST_HITCH_MS):
    hitches, ms, worst_ms, pesto_p95_ms, scope = parse(text)
    failures = []
    if seed in BASELINE:
        max_hitches, max_ms = limits(seed)
        summary = f"scroll budget ({seed}): {hitches} hitches / {ms} ms against {max_hitches} / {max_ms}"
        if hitches > max_hitches or ms > max_ms:
            failures.append("hitches or total hitch ms exceeded baseline")
    else:
        summary = f"scroll report ({seed}): {hitches} hitches / {ms} ms (no historical baseline yet)"

    extras = []
    if worst_ms is None:
        failures.append("missing 'worst ... ms' hitch summary in benchmark output")
    else:
        extras.append(f"worst {worst_ms:.0f} ms <= {max_worst_ms:.0f} ms")
        if worst_ms > max_worst_ms:
            failures.append(f"worst single hitch {worst_ms:.0f} ms > {max_worst_ms:.0f} ms")
    if pesto_p95_ms is None:
        failures.append("missing 'frame lifetime ms (Pesto|display, n=...)' summary in benchmark output")
    else:
        extras.append(f"{scope} p95 {pesto_p95_ms:.1f} ms <= {max_p95_ms:.1f} ms")
        if pesto_p95_ms > max_p95_ms:
            failures.append(f"{scope} frame lifetime p95 {pesto_p95_ms:.1f} ms > {max_p95_ms:.1f} ms")
    if extras:
        summary += " | " + ", ".join(extras)
    return summary, failures


def main():
    seed = sys.argv[1]
    summary, failures = evaluate(seed, sys.stdin.read())
    print(summary)
    if failures:
        raise SystemExit("check-budget: " + "; ".join(failures))


if __name__ == "__main__":
    main()
