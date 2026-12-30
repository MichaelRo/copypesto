#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Reads an Instruments export of the Animation Hitches table (xctrace export XML) and prints the hitch summary;
scripts/profile-scroll.sh runs it."""
import sys, xml.etree.ElementTree as ET
def parse_ns(raw):
    text = raw.strip()
    return int(text) if text.isdigit() else None


def rows(path):
    try:
        root = ET.parse(path).getroot()
    except ET.ParseError as exc:
        raise SystemExit(f"hitches: malformed XML in {path}: {exc}")
    ids = {}
    def val(e):
        ref = e.get('ref')
        if ref:
            return ids.get(ref, ('', '', e.tag))
        v = (e.text or '', e.get('fmt') or '', e.tag)
        if e.get('id'):
            ids[e.get('id')] = v
        for c in e:
            val(c)
        return v
    out = []
    for r in root.iter('row'):
        out.append([val(c) for c in r])
    return out


base = sys.argv[1]
h = rows(f'{base}-hitches.xml')
fl = rows(f'{base}-hitches-frame-lifetimes.xml')
pest = [r for r in h if len(r) >= 3 and parse_ns(r[1][0]) is not None and 'Pesto' in r[2][1]]
dur = [parse_ns(r[1][0]) / 1e6 for r in pest]
print('frames recorded (all procs):', len(fl))
print('pesto hitches:', len(pest), 'total ms %.0f' % sum(dur), 'worst %.0f ms' % (max(dur) if dur else 0))
durs = sorted(dur, reverse=True)
print('top hitches ms:', [round(x) for x in durs[:8]])
fd = [parse_ns(r[1][0]) / 1e6 for r in fl if len(r) >= 2 and parse_ns(r[1][0]) is not None]
if fd:
    fd.sort()
    print('frame lifetime ms: median %.1f p95 %.1f max %.1f' % (fd[len(fd)//2], fd[int(len(fd)*.95)], fd[-1]))

has_process_col = any(c[2] == 'process' for r in fl for c in r)
pesto_fl_rows = [
    (parse_ns(r[0][0]), idx, parse_ns(r[1][0]) / 1e6)
    for idx, r in enumerate(fl)
    if len(r) >= 2 and parse_ns(r[1][0]) is not None and any('Pesto' in c[1] for c in r)
]
if pesto_fl_rows:
    scoped_rows, scope_label = pesto_fl_rows, 'Pesto'
elif not has_process_col:
    scoped_rows = [
        (parse_ns(r[0][0]), idx, parse_ns(r[1][0]) / 1e6)
        for idx, r in enumerate(fl)
        if len(r) >= 2 and parse_ns(r[1][0]) is not None
    ]
    scope_label = 'display'
else:
    scoped_rows, scope_label = [], 'Pesto'

if scoped_rows:
    scoped_rows.sort(key=lambda item: (item[0] is None, item[0] or 0, item[1]))
    scoped_fl_raw = [item[2] for item in scoped_rows]
    scoped_fl = sorted(scoped_fl_raw)
    print('frame lifetime ms (%s, n=%d): median %.1f p95 %.1f max %.1f' % (
        scope_label, len(scoped_fl), scoped_fl[len(scoped_fl)//2], scoped_fl[int(len(scoped_fl)*.95)], scoped_fl[-1]
    ))
    if len(scoped_fl_raw) >= 16:
        q = len(scoped_fl_raw) // 4
        parts = []
        for idx in range(4):
            seg = sorted(scoped_fl_raw[idx*q : (idx+1)*q if idx < 3 else len(scoped_fl_raw)])
            parts.append('Q%d(p50=%.1f p95=%.1f max=%.1f)' % (
                idx + 1, seg[len(seg)//2], seg[int(len(seg)*.95)], seg[-1]
            ))
        print('frame lifetime quartiles (%s, time-ordered):' % scope_label, ' | '.join(parts))
if len(pest) >= 4:
    times = [parse_ns(r[0][0]) for r in pest]
    if all(t is not None for t in times) and max(times) > min(times):
        t0, span = min(times), max(times) - min(times)
        q_counts = [0, 0, 0, 0]
        q_ms = [0.0, 0.0, 0.0, 0.0]
        for r, ts in zip(pest, times):
            qi = min(3, ((ts - t0) * 4) // span)
            q_counts[qi] += 1
            q_ms[qi] += parse_ns(r[1][0]) / 1e6
        print('pesto hitch quartiles (time-ordered):', ' | '.join(
            'Q%d(%d/%.0fms)' % (i + 1, q_counts[i], q_ms[i]) for i in range(4)
        ))
