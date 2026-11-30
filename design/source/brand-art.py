# SPDX-License-Identifier: MIT
"""Draws Pesto's brand art: the app icons, the empty-state pictures and the jar.

    python3 design/source/brand-art.py <output dir>            SVGs and 1024 px PNGs, one folder
    python3 design/source/brand-art.py --catalog               Sources/Resources/Assets.xcassets
    python3 design/source/brand-art.py --mobile                Sources/Mobile/Resources/Assets.xcassets (welcome layers)
    python3 design/source/brand-art.py --wordmark              macOS + iOS wordmark assets and docs/images/wordmark-*.svg

PNGs are rendered with qlmanage (it honours the drop shadows, but paints on white) and then masked to the icon's
rounded rectangle by mask-icon.swift. Needs macOS and Xcode."""
import json
import os
import subprocess
import sys
import tempfile

C = dict(basil="#2F7A49", basilL="#6DBE85", tint="#529D6E", garlic="#FAF7EE", parm="#F6EFD9", pine="#EBD9B4",
         gold="#C9A227", mortar="#2B2F2A", near="#1F2320", shade="#1F5A36", lift="#3E9160")
FONT = "-apple-system, BlinkMacSystemFont, 'SF Pro Text', system-ui, sans-serif"
MONO = "ui-monospace, 'SF Mono', Menlo, monospace"

def page(title, w, h, body, helmet=""):
    return f"""<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<title>{title}</title>
<script src="./support.js"></script>
</head>
<body>
<x-dc>
<helmet>
<style>
body{{margin:0}}
{helmet}
</style>
</helmet>
<div style="width: {w}px; height: {h}px; box-sizing: border-box; position: relative; overflow: hidden; font-family: {FONT}; color: {C['mortar']}; background: {C['garlic']}">
{body}
</div>
</x-dc>
<script type="text/x-dc" data-dc-script data-props='{{"$preview":{{"width":{w},"height":{h}}}}}'>
class Component extends DCLogic {{
renderVals() {{ return {{}}; }}
}}
</script>
</body>
</html>
"""

PATH_P = "M324,272 H446 A108,108 0 0 1 446,488 H412 V592 H324 Z M412,342 H446 A38,38 0 0 1 446,418 H412 Z"
LEAF = "M340,524 A190,190 0 0 1 524,340 A190,190 0 0 1 340,524 Z"
# The jar (design board, 2026-11-25, "C1"), the same geometry as icon-layers.swift: lid, a gap, body, the P.
RRW = lambda x, y, w, h, r: (f"M{x+r},{y} H{x+w-r} A{r},{r} 0 0 1 {x+w},{y+r} V{y+h-r} A{r},{r} 0 0 1 {x+w-r},{y+h} "
                             f"H{x+r} A{r},{r} 0 0 1 {x},{y+h-r} V{y+r} A{r},{r} 0 0 1 {x+r},{y} Z")
JAR = ("M389,341 H635 A184,184 0 0 1 819,525 V763 A98,98 0 0 1 721,861 H303 A98,98 0 0 1 205,763 V525 "
       "A184,184 0 0 1 389,341 Z")
RR = lambda x, y, s, r: (f"M{x+r},{y} H{x+s-r} A{r},{r} 0 0 1 {x+s},{y+r} V{y+s-r} A{r},{r} 0 0 1 {x+s-r},{y+s} "
                         f"H{x+r} A{r},{r} 0 0 1 {x},{y+s-r} V{y+r} A{r},{r} 0 0 1 {x+r},{y} Z")

def icon(pid, g1, g2, front, mid, back, mark, kind="P", mark2=None, extra="", glass=True, ring=None, mono=False, hl=0.55):
    o, card, step, rad = 162, 540, 80, 150
    p = pid
    markpath = PATH_P if kind == "P" else LEAF
    markattr = 'fill-rule="evenodd"' if kind == "P" else ""
    vein = ""
    if kind == "leaf":
        vein = f'<path d="M352,512 L512,352" stroke="{front}" stroke-width="16" stroke-linecap="round" fill="none"/>'
    ringsvg = f'<rect x="100" y="100" width="824" height="824" rx="185" fill="none" stroke="{ring}" stroke-width="6"/>' if ring else ""
    bgfill = f"url(#{p}g)" if g2 else g1
    return f"""<svg viewBox="0 0 1024 1024" width="100%" height="100%" xmlns="http://www.w3.org/2000/svg" role="img" aria-label="Pesto icon">
<defs>
<linearGradient id="{p}g" x1="0.2" y1="0" x2="0.75" y2="1"><stop offset="0" stop-color="{g1}"/><stop offset="1" stop-color="{g2 or g1}"/></linearGradient>
<linearGradient id="{p}h" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#fff" stop-opacity="{hl}"/><stop offset="0.5" stop-color="#fff" stop-opacity="0"/></linearGradient>
<filter id="{p}s" x="-20%" y="-20%" width="140%" height="150%"><feDropShadow dx="0" dy="20" stdDeviation="22" flood-color="#000" flood-opacity="0.35"/></filter>
<filter id="{p}b" x="-10%" y="-10%" width="120%" height="125%"><feDropShadow dx="0" dy="10" stdDeviation="12" flood-color="#000" flood-opacity="0.28"/></filter>
</defs>
<rect x="100" y="100" width="824" height="824" rx="185" fill="{bgfill}"/>
{ringsvg}
{extra}
<g transform="translate(100 100) scale(0.8046)">
<path d="{RRW(291, 162, 442, 113, 56.5)}" fill="{front}" filter="url(#{p}b)"/>
<path d="{JAR}" fill="{front}" filter="url(#{p}s)"/>
<path d="{JAR}" fill="url(#{p}h)"/>
<g transform="translate(80 179)"><path d="{markpath}" fill="{mark}" {markattr}/></g>
{vein}
</g>
</svg>"""

GLOW = ('<defs><radialGradient id="{p}glow" cx="0.78" cy="0.12" r="0.7"><stop offset="0" stop-color="#C9A227" stop-opacity="{o}"/>'
        '<stop offset="1" stop-color="#C9A227" stop-opacity="0"/></radialGradient></defs>'
        '<rect x="100" y="100" width="824" height="824" rx="185" fill="url(#{p}glow)"/>')
VEIN = ('<g fill="none" stroke="#8C8676" stroke-linecap="round">'
        '<path d="M140,270 C300,310 380,200 520,330 S760,430 890,330" stroke-width="3" opacity="0.22"/>'
        '<path d="M520,330 C565,400 540,465 605,525" stroke-width="2" opacity="0.18"/>'
        '<path d="M215,885 C330,760 425,825 560,700 S800,640 905,560" stroke-width="2.5" opacity="0.2"/></g>')
CHARCOAL = dict(g1="#3A3F37", g2=C['near'], front=C['garlic'], mid=(C['garlic'], 0.5), back=(C['garlic'], 0.28))

# One rule for every icon: the ground carries the theme, the cards stay garlic glass, the P is the theme's light accent.
# Variant "A" is charcoal Parmesan and marble Mortar; "B" is cream Parmesan and charcoal Mortar (ADR 0013).
VARIANT = "A"
ICONS = {
    "Basil": lambda p: dict(g1=C['lift'], g2=C['shade'], front=C['garlic'], mid=(C['parm'], 0.6), back=(C['parm'], 0.32), mark=C['basil']),
    "Parmesan": lambda p: (dict(CHARCOAL, mark="#7A5F00", extra=GLOW.format(p=p, o=0.65)) if VARIANT == "A" else
                           dict(g1="#FBF5E0", g2="#E6D7A3", front="#FFFFFF", mid=("#C9A227", 0.32), back=("#C9A227", 0.18), mark="#7A5F00",
                                ring="#D9CFAE", hl=0.0, extra=GLOW.format(p=p, o=0.55))),
    "PineNut": lambda p: dict(g1=C['pine'], g2="#D2BA86", front=C['garlic'], mid=("#8A4F16", 0.30), back=("#8A4F16", 0.16), mark="#8A4F16", ring="#CDBB8E", hl=0.0),
    "Mortar": lambda p: (dict(g1="#E6E1D4", g2="#C9C2AF", front="#FFFFFF", mid=("#3F5446", 0.24), back=("#3F5446", 0.12), mark="#3F5446",
                              ring="#C9C4B4", hl=0.0, extra=VEIN) if VARIANT == "A" else dict(CHARCOAL, mark="#3F5446")),
}


def pine(x, y, r, c=C['pine']):
    return f'<ellipse cx="{x}" cy="{y}" rx="13" ry="6" transform="rotate({r} {x} {y})" fill="{c}" stroke="#C9B27E" stroke-width="1.5"/>'
def leaf(cx, cy, size, rot, fill, vein="#2F7A49"):
    s = size
    return (f'<g transform="translate({cx} {cy}) rotate({rot})"><path d="M0,0 A{s},{s} 0 0 1 {s*0.9},{-s*0.9} A{s},{s} 0 0 1 0,0 Z" fill="{fill}"/>'
            f'<path d="M4,-4 L{s*0.82},{-s*0.82}" stroke="{vein}" stroke-width="3" stroke-linecap="round" opacity="0.6"/></g>')
card_svg = lambda x, y, rot, fills: (f'<g transform="rotate({rot} {x+70} {y+90})"><rect x="{x}" y="{y}" width="140" height="180" rx="14" fill="{C["garlic"]}" stroke="#D9CFAE" stroke-width="2"/>'
    f'<rect x="{x+18}" y="{y+22}" width="70" height="8" rx="4" fill="{fills}" opacity="0.9"/><rect x="{x+18}" y="{y+44}" width="100" height="6" rx="3" fill="{C["mortar"]}" opacity="0.16"/>'
    f'<rect x="{x+18}" y="{y+60}" width="88" height="6" rx="3" fill="{C["mortar"]}" opacity="0.16"/><rect x="{x+18}" y="{y+76}" width="96" height="6" rx="3" fill="{C["mortar"]}" opacity="0.16"/></g>')
jar = f"""<svg viewBox="0 0 1200 630" width="1200" height="630" xmlns="http://www.w3.org/2000/svg" role="img" aria-label="A jar of pesto on a shelf with clipboard cards">
<defs>
<radialGradient id="jg1" cx="0.5" cy="0.45" r="0.6"><stop offset="0" stop-color="{C['tint']}" stop-opacity="0.22"/><stop offset="1" stop-color="{C['tint']}" stop-opacity="0"/></radialGradient>
<radialGradient id="jg2" cx="0.9" cy="0.05" r="0.5"><stop offset="0" stop-color="{C['gold']}" stop-opacity="0.22"/><stop offset="1" stop-color="{C['gold']}" stop-opacity="0"/></radialGradient>
<linearGradient id="jp" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="{C['lift']}"/><stop offset="1" stop-color="{C['basil']}"/></linearGradient>
<clipPath id="jc"><path d="{RR(470, 210, 260, 56).replace('V', 'V')}"/></clipPath>
<clipPath id="jbody"><rect x="470" y="210" width="260" height="260" rx="56"/></clipPath>
</defs>
<rect width="1200" height="630" fill="{C['parm']}"/>
<rect width="1200" height="630" fill="url(#jg1)"/><rect width="1200" height="630" fill="url(#jg2)"/>
{card_svg(150, 270, -7, C['basil'])}{card_svg(270, 250, 3, C['gold'])}
<rect x="90" y="470" width="1020" height="16" rx="8" fill="#DCC9A0"/><rect x="90" y="486" width="1020" height="6" rx="3" fill="{C['mortar']}" opacity="0.1"/>
<rect x="500" y="170" width="200" height="46" rx="10" fill="{C['garlic']}" fill-opacity="0.75" stroke="#D9CFAE" stroke-width="3"/>
<rect x="470" y="210" width="260" height="260" rx="56" fill="{C['garlic']}" fill-opacity="0.6" stroke="#D9CFAE" stroke-width="3"/>
<g clip-path="url(#jbody)"><path d="M470,296 Q515,280 560,296 T650,296 T730,290 V470 H470 Z" fill="url(#jp)"/>
<path d="M470,296 Q515,280 560,296 T650,296 T730,290" fill="none" stroke="{C['tint']}" stroke-width="4" opacity="0.5"/></g>
<rect x="505" y="322" width="190" height="118" rx="16" fill="{C['garlic']}"/>
{leaf(538, 416, 46, 0, C['basil'])}{leaf(582, 400, 30, 8, C['tint'])}
<rect x="626" y="372" width="56" height="8" rx="4" fill="{C['mortar']}" opacity="0.6"/><rect x="626" y="390" width="40" height="6" rx="3" fill="{C['mortar']}" opacity="0.2"/>
<rect x="490" y="226" width="14" height="224" rx="7" fill="#fff" opacity="0.4"/>
<rect x="488" y="138" width="224" height="40" rx="12" fill="{C['gold']}"/><rect x="488" y="138" width="224" height="12" rx="6" fill="#fff" opacity="0.22"/>
{leaf(820, 470, 120, -35, C['basil'])}{leaf(830, 470, 100, -85, C['tint'])}{leaf(838, 468, 90, 10, C['lift'])}
<path d="M826,470 q-6,-30 6,-60" stroke="{C['basil']}" stroke-width="5" fill="none" stroke-linecap="round"/>
{pine(930, 462, 20)}{pine(965, 466, -12)}{pine(1000, 463, 35)}{pine(905, 468, 5)}{pine(780, 466, -25)}
</svg>"""

SV = lambda inner: f'<svg viewBox="0 0 360 240" width="360" height="240" xmlns="http://www.w3.org/2000/svg" role="img" aria-label="Illustration">{inner}</svg>'
cardshape = lambda x, y, w, h, fill=C['garlic'], stroke="#D9CFAE", dash="": f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="12" fill="{fill}" stroke="{stroke}" stroke-width="2" {dash}/>'
shelf = '<rect x="40" y="184" width="280" height="10" rx="5" fill="#DCC9A0"/>'
a1 = SV(shelf + cardshape(120, 70, 120, 114, fill="none", stroke=C['basil'], dash='stroke-dasharray="7 7"') + leaf(176, 150, 40, 0, C['basil']) + pine(260, 180, 15) + pine(285, 181, -20))
a2 = SV(shelf + cardshape(70, 84, 100, 100) + cardshape(120, 70, 100, 114) + '<circle cx="232" cy="110" r="34" fill="none" stroke="'+C['basil']+'" stroke-width="9"/><path d="M257,135 L292,170" stroke="'+C['basil']+'" stroke-width="10" stroke-linecap="round"/>')
a3 = SV(shelf + cardshape(100, 56, 160, 128) + f'<rect x="150" y="96" width="20" height="48" rx="6" fill="{C["basil"]}"/><rect x="190" y="96" width="20" height="48" rx="6" fill="{C["basil"]}"/>')
a4 = SV(shelf + cardshape(100, 56, 160, 128) + f'<path d="M180,78 L222,94 V132 Q222,160 180,176 Q138,160 138,132 V94 Z" fill="{C["basil"]}"/>' + leaf(166, 150, 34, 0, C['garlic'], vein=C['basil']))
a5 = SV(shelf + cardshape(100, 56, 160, 128) + f'<path d="M180,86 L224,160 H136 Z" fill="{C["gold"]}" stroke="{C["gold"]}" stroke-width="8" stroke-linejoin="round"/><rect x="176" y="112" width="8" height="26" rx="4" fill="{C["mortar"]}"/><circle cx="180" cy="148" r="4.5" fill="{C["mortar"]}"/>')
a6 = SV(f'<rect x="40" y="184" width="280" height="10" rx="5" fill="#DCC9A0"/>' + cardshape(70, 100, 70, 84) + cardshape(86, 86, 70, 98)
        + f'<rect x="196" y="96" width="86" height="88" rx="22" fill="{C["garlic"]}" fill-opacity="0.7" stroke="#D9CFAE" stroke-width="2"/><path d="M196,150 Q216,140 239,150 T282,148 V162 Q282,184 260,184 H218 Q196,184 196,162 Z" fill="{C["basil"]}"/><rect x="190" y="82" width="98" height="16" rx="6" fill="{C["gold"]}"/>' + leaf(238, 172, 18, 0, C['garlic']))

STATES = {"NoClips": a1, "NoResults": a2, "Paused": a3, "Blocked": a4, "Unavailable": a5, "Welcome": a6}

# The iPhone and iPad welcome (ADR 0057) moves its art, so each picture is a stack of layers on one 360 x 240 canvas
# that the app draws on top of each other. No filters: the asset catalog's SVG reader does not draw them.
def bars(x, y, accent, widths=(50, 44, 48)):
    lines = "".join(f'<rect x="{x}" y="{y + 14 + 12 * i}" width="{w}" height="5" rx="2.5" fill="{C["mortar"]}" opacity="0.16"/>'
                    for i, w in enumerate(widths))
    return f'<rect x="{x}" y="{y}" width="34" height="6" rx="3" fill="{accent}" opacity="0.9"/>' + lines

slot = lambda x, y, w, h: (f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="8" fill="none" stroke="{C["basil"]}" '
                           f'stroke-width="2" stroke-dasharray="5 5" opacity="0.55"/>')

def basil_icon(x, y, size):
    o, card, step, rad = 162, 540, 80, 150
    ground = f'<rect x="100" y="100" width="824" height="824" rx="185" fill="url(#bg)"/>'
    cards = (f'<path d="{RR(o + 2 * step, o + 2 * step, card, rad)}" fill="{C["parm"]}" fill-opacity="0.32"/>'
             f'<path d="{RR(o + step, o + step, card, rad)}" fill="{C["parm"]}" fill-opacity="0.6"/>'
             f'<path d="{RR(o, o, card, rad)}" fill="{C["garlic"]}"/><path d="{PATH_P}" fill="{C["basil"]}" fill-rule="evenodd"/>')
    scale = size / 824
    return (f'<defs><linearGradient id="bg" x1="0.2" y1="0" x2="0.75" y2="1"><stop offset="0" stop-color="{C["lift"]}"/>'
            f'<stop offset="1" stop-color="{C["shade"]}"/></linearGradient></defs>'
            f'<g transform="translate({x} {y}) scale({scale}) translate(-100 -100)">{ground}'
            f'<g transform="translate(100 100) scale(0.8046)">{cards}</g></g>')

def wordmark_svg(color="#000000"):
    return (
        '<svg viewBox="0 0 91 32" width="91" height="32" xmlns="http://www.w3.org/2000/svg">'
        f'<g fill="{color}" fill-rule="evenodd">'
        '<path d="M3.5,8.0 C4.5,8.0 5.3,8.6 5.4,9.5 C6.9,8.2 8.9,7.6 11.1,7.6 C15.9,7.6 19.3,11.1 19.3,16.0 '
        'C19.3,20.9 15.9,24.4 11.1,24.4 C8.9,24.4 6.9,23.6 5.6,22.2 V28.6 C5.6,29.7 4.7,30.5 3.6,30.5 '
        'C2.5,30.5 1.7,29.7 1.7,28.6 V9.8 C1.7,8.7 2.5,8.0 3.5,8.0 Z '
        'M10.7,11.0 C7.8,11.0 5.6,13.1 5.6,16.0 C5.6,18.9 7.8,21.0 10.7,21.0 '
        'C13.6,21.0 15.5,18.9 15.5,16.0 C15.5,13.1 13.6,11.0 10.7,11.0 Z"/>'
        '<path d="M29.8,7.6 C34.6,7.6 37.8,10.9 37.8,15.5 C37.8,16.6 37.2,17.2 36.0,17.2 H25.5 '
        'C25.9,19.6 27.8,21.1 30.4,21.1 C32.2,21.1 33.4,20.5 34.5,19.6 C35.2,19.0 36.2,19.0 36.9,19.7 '
        'C37.6,20.4 37.5,21.4 36.7,22.1 C35.0,23.6 32.8,24.4 30.2,24.4 C25.2,24.4 21.6,21.0 21.6,16.0 '
        'C21.6,11.1 25.0,7.6 29.8,7.6 Z '
        'M29.8,10.7 C27.5,10.7 25.9,12.2 25.5,14.4 H34.0 C33.8,12.1 32.2,10.7 29.8,10.7 Z"/>'
        '<path d="M47.4,7.6 C50.3,7.6 52.6,8.6 53.9,10.1 C54.5,10.8 54.4,11.8 53.7,12.4 '
        'C53.0,13.0 52.0,12.9 51.3,12.2 C50.4,11.2 49.1,10.7 47.4,10.7 C45.6,10.7 44.4,11.4 44.4,12.4 '
        'C44.4,13.4 45.4,13.9 47.8,14.4 L49.3,14.7 C53.0,15.4 54.8,17.0 54.8,19.5 '
        'C54.8,22.5 52.0,24.4 47.8,24.4 C44.5,24.4 41.9,23.2 40.5,21.5 C39.9,20.8 40.0,19.8 40.7,19.2 '
        'C41.4,18.6 42.4,18.7 43.1,19.5 C44.1,20.7 45.7,21.3 47.8,21.3 C49.9,21.3 51.1,20.6 51.1,19.5 '
        'C51.1,18.5 50.1,18.0 47.8,17.5 L46.2,17.2 C42.6,16.5 40.8,14.9 40.8,12.5 '
        'C40.8,9.6 43.4,7.6 47.4,7.6 Z"/>'
        '<path d="M62.3,3.6 C63.4,3.6 64.2,4.4 64.2,5.5 V8.2 H67.3 C68.3,8.2 69.0,8.9 69.0,9.8 '
        'C69.0,10.7 68.3,11.4 67.3,11.4 H64.2 V18.7 C64.2,20.3 65.0,21.0 66.6,21.0 '
        'C67.0,21.0 67.4,21.0 67.8,20.9 C68.7,20.7 69.5,21.3 69.6,22.2 C69.7,23.1 69.1,23.9 68.1,24.1 '
        'C67.4,24.3 66.7,24.4 66.0,24.4 C62.3,24.4 60.4,22.6 60.4,19.0 V11.4 H58.3 '
        'C57.3,11.4 56.6,10.7 56.6,9.8 C56.6,8.9 57.3,8.2 58.3,8.2 H60.4 V5.5 C60.4,4.4 61.2,3.6 62.3,3.6 Z"/>'
        '<path d="M80.1,7.6 C85.1,7.6 88.8,11.1 88.8,16.0 C88.8,20.9 85.1,24.4 80.1,24.4 '
        'C75.1,24.4 71.4,20.9 71.4,16.0 C71.4,11.1 75.1,7.6 80.1,7.6 Z '
        'M80.1,11.0 C77.1,11.0 75.2,13.1 75.2,16.0 C75.2,18.9 77.1,21.0 80.1,21.0 '
        'C83.1,21.0 85.0,18.9 85.0,16.0 C85.0,13.1 83.1,11.0 80.1,11.0 Z"/>'
        '</g></svg>'
    )


MOBILE_ART = {
    "WelcomeShelf": SV(shelf),
    "WelcomeJar": SV(f'<rect x="196" y="96" width="86" height="88" rx="22" fill="{C["garlic"]}" fill-opacity="1" stroke="#D9CFAE" stroke-width="2"/>'
                     f'<path d="M196,150 Q216,140 239,150 T282,148 V162 Q282,184 260,184 H218 Q196,184 196,162 Z" fill="{C["basil"]}"/>'
                     f'<rect x="190" y="82" width="98" height="16" rx="6" fill="{C["gold"]}"/>'
                     + pine(54, 180, 10) + pine(72, 181, -20) + pine(306, 180, 15)),
    "WelcomeLeaf": SV(leaf(238, 172, 18, 0, C['garlic'])),
    "WelcomeCard": SV(cardshape(86, 86, 70, 98) + bars(96, 100, C['basil'])),
    "SyncMac": SV(cardshape(28, 84, 100, 100) + "".join(f'<circle cx="{42 + 10 * i}" cy="96" r="3" fill="{C["mortar"]}" opacity="0.25"/>' for i in range(3))
                  + f'<rect x="28" y="106" width="100" height="2" fill="#D9CFAE"/>' + slot(56, 118, 44, 56)),
    "SyncPhone": SV(f'<rect x="240" y="64" width="72" height="120" rx="18" fill="{C["garlic"]}" stroke="#D9CFAE" stroke-width="2"/>'
                    f'<rect x="264" y="73" width="24" height="6" rx="3" fill="{C["mortar"]}" opacity="0.25"/>'
                    f'<rect x="254" y="90" width="44" height="5" rx="2.5" fill="{C["mortar"]}" opacity="0.16"/>'
                    f'<rect x="254" y="100" width="32" height="5" rx="2.5" fill="{C["mortar"]}" opacity="0.16"/>' + slot(254, 118, 44, 56)),
    "SyncBasil": SV(basil_icon(140, 104, 80)),
    "PestoWordmark": wordmark_svg("#000000"),
    "SyncCard": SV(cardshape(56, 118, 44, 56) + f'<rect x="64" y="127" width="18" height="5" rx="2.5" fill="{C["basil"]}" opacity="0.9"/>'
                   + f'<rect x="64" y="139" width="28" height="4" rx="2" fill="{C["mortar"]}" opacity="0.16"/>'
                   + f'<rect x="64" y="148" width="22" height="4" rx="2" fill="{C["mortar"]}" opacity="0.16"/>'),
}


def render_png(svg_path, size, out_png, transparent=False):
    with tempfile.TemporaryDirectory() as tmp:
        subprocess.run(["qlmanage", "-t", "-s", str(size), "-o", tmp, svg_path], check=True, capture_output=True)
        rendered = os.path.join(tmp, os.path.basename(svg_path) + ".png")
        if transparent:
            mask = os.path.join(os.path.dirname(os.path.abspath(__file__)), "mask-icon.swift")
            subprocess.run(["swift", mask, rendered, out_png], check=True, capture_output=True)
        else:
            os.replace(rendered, out_png)


def icon_svg(name):
    return icon("i" + name, **ICONS[name]("i" + name)).replace('width="100%" height="100%"', 'width="1024" height="1024"')


def write(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w") as handle:
        handle.write(text)


MOBILE_TEMPLATE_ART = {"PestoWordmark"}


def imageset(root, name, filename, vector, template=False):
    props = {}
    if vector:
        props["preserves-vector-representation"] = True
    if template:
        props["template-rendering-intent"] = "template"
    contents = {"images": [{"filename": filename, "idiom": "universal"}], "info": {"author": "xcode", "version": 1}}
    if props:
        contents["properties"] = props
    write(os.path.join(root, name + ".imageset", "Contents.json"), json.dumps(contents, indent=2) + "\n")
    return os.path.join(root, name + ".imageset", filename)


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    if sys.argv[1] == "--mobile":
        root = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "Sources", "Mobile", "Resources", "Assets.xcassets")
        write(os.path.join(root, "Contents.json"), json.dumps({"info": {"author": "xcode", "version": 1}}, indent=2) + "\n")
        for name, art in MOBILE_ART.items():
            write(imageset(root, name, name + ".svg", True, template=name in MOBILE_TEMPLATE_ART), art)
    elif sys.argv[1] == "--wordmark":
        base = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..")
        write(imageset(os.path.join(base, "Sources", "Resources", "Assets.xcassets"), "PestoWordmark", "PestoWordmark.svg", True, template=True), wordmark_svg("#000000"))
        write(imageset(os.path.join(base, "Sources", "Mobile", "Resources", "Assets.xcassets"), "PestoWordmark", "PestoWordmark.svg", True, template=True), wordmark_svg("#000000"))
        write(os.path.join(base, "docs", "images", "wordmark-light.svg"), wordmark_svg(C["basil"]))
        write(os.path.join(base, "docs", "images", "wordmark-dark.svg"), wordmark_svg(C["basilL"]))
    elif sys.argv[1] == "--catalog":
        root = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "Sources", "Resources", "Assets.xcassets")
        for name in ICONS:
            with tempfile.TemporaryDirectory() as tmp:
                svg = os.path.join(tmp, "AppIcon" + name + ".svg")
                write(svg, icon_svg(name))
                render_png(svg, 1024, imageset(root, "AppIcon" + name, "AppIcon" + name + ".png", False), transparent=True)
        for name, art in STATES.items():
            write(imageset(root, "Illustration" + name, "Illustration" + name + ".svg", True), art)
        write(imageset(root, "PestoWordmark", "PestoWordmark.svg", True, template=True), wordmark_svg("#000000"))
    else:
        out = sys.argv[1]
        for name in ICONS:
            svg = os.path.join(out, "AppIcon" + name + ".svg")
            write(svg, icon_svg(name))
            render_png(svg, 1024, os.path.join(out, "AppIcon" + name + ".png"), transparent=True)
        for name, art in STATES.items():
            write(os.path.join(out, "Illustration" + name + ".svg"), art)
        write(os.path.join(out, "Jar.svg"), jar)


main()
