# 0100. The jar's letter is a lowercase p, and the wordmark is set in Nunito

Status: Accepted (owner, 2026-12-03, design board round 2)

Supersedes ADR 0069 for the jar's letter only: the jar (lid, gap, shouldered body, the sizes and the layers) and the rest of 0069 stand.

## Context
ADR 0069 put a capital P, drawn by hand from a stem and a bowl, on the jar. The wordmark was drawn by hand too, a lowercase
`pesto` with a leaf. Neither was a real typeface, so the two did not match, and each generator kept its own copy of the letter.
The owner compared four open-licence families on the jar and picked Nunito: a lowercase p in the icon and `pesto` in the
wordmark, so the mark and the name read as one thing.

## Decision
- **The jar's letter is a lowercase p in Nunito Black (weight 900),** replacing the capital P. The Icon Composer layers keep
  their names (`letter`, `letter-dark`) and stay one single-colour path each.
- **The wordmark is `pesto` in Nunito Bold (weight 700),** one color, no leaf, a template image in both apps.
- **One master holds both.** `design/source/make-master.swift` cuts the outlines from the font (overlaps resolved) and writes
  `design/master/pesto-jar.svg` and `pesto-jar-geometry.json`. `brand-art.py` and `icon-layers.swift` read the JSON, so no
  generator draws a letter and none needs the font. The outlines are committed as path data; **the font file is never
  committed and the app has no runtime font.** Nunito is SIL OFL 1.1, and its notice is in `THIRD-PARTY-NOTICES.md`.
- **The wordmark's box is cut to the ink,** a descender included, so its aspect ratio is 95.38 : 32. The iPhone toolbar and
  sidebar take the size from `WordmarkMetrics`: 25 pt tall keeps the x-height the old wordmark had at 28 pt. About draws it
  32 pt tall (was 36) for the same reason.
- `BrandMasterTests` fails when a shipped wordmark or letter layer differs from the master.

## Consequences
- The menu bar glyph still draws a capital-P cut-out. The next change redraws it as a lowercase p by hand on the pixel grid, because a font outline blurs at 18 pt.
- Pictures, the website and the film show the old letter until they are retaken (`make pictures`, `make teaser`, the website's icons).
- The Welcome step that shows the app icon on iPhone now draws the jar, not the retired card stack.

## Docs affected
- `design/README.md`, `docs/design-language.md`, `README.md` (header), `TRADEMARKS.md`, `THIRD-PARTY-NOTICES.md`
- `decisions/README.md`, `docs/retired-terms.txt`
