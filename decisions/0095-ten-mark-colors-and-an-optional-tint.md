# 0095. Ten mark colors and an optional tint

Status: Accepted (owner, 2026-12-03, chosen on a design board)

Amends ADR 0089 and the last line of ADR 0097 ("Marks stay at the six colors") (the palette grows from six to ten colors, two light values change, and a card can take a tint). The rest
of 0089 stands.

## Context
- Six colors ran out quickly for people who mark many clips. A seventh to tenth color has to stay distinguishable from
  the first six and read on every theme's ground.
- The tab and the dot find marked clips along a row, but on a shelf of text cards a wash of the color is what the eye
  catches first. A wash must not cost the card's text its contrast, and it must never sit on a picture.

## Decision
- **Ten colors** (light / dark), in menu order: Red C90D23 / FF7979, Orange B85A00 / FFA14B, Yellow EEDA37 (edge 6B5E00) /
  F7E04F, Green 317F04 / 66D45C, Blue 1A73D5 / 5ABDF2, Purple 852FBC / C583F3, Pink CC2F7C / FF8DC0, Teal 0B7E7A / 4FD6C8,
  Brown 7A4B22 / B98A62, Graphite 4D535B / A1A5AB (`ClipMarkStyle`). Light Orange moves from C26300 and light Green from
  368705 so the mark still reads at 3:1 on its own wash. The first six keep their stored names; the new four are `pink`,
  `teal`, `brown` and `graphite`, and a name is never renamed.
- **One shape.** Every mark draws as a circle. Only under Differentiate Without Color does the dot take a shape: circle,
  triangle, square, diamond, hexagon, star, then heart (Pink), drop (Teal), cross (Brown) and crescent (Graphite). The
  figures are drawn paths (`MarkFigure`), not SF Symbols, because the dot is filled, ringed and stroked as one shape; each
  was looked at at the 10 pt dot size. There is no shape the person chooses.
- **Mark style: Tab, Tint or Both, Both by default** (`Setting.markStyle`, Settings → Appearance → Cards on the Mac,
  Appearance on iOS; `MarkStyleChoice`). `MarkStyle.decide` in Core is the one rule:
  - Tab is the tab at the card's top edge and the dot. Tint is a wash of the mark's color over the card's fill and the
    dot. Both is all three.
  - The tint is for text-like cards only (text, large text, code, a link without a picture, a snippet, a file without a
    thumbnail), 12 percent in light and 10 percent in dark. A picture, a GIF, a color, a link with its picture, a file's
    thumbnail and a covered card never tint and always show the tab.
  - A selected card sets its tint aside, so the selection wash and the accent border show; the dot stays, and the tab
    shows even in Tint, so a selected card is never unmarked.
  - The tint sits under the foot glow and leaves its rule as it was (ADR 0068).
- **Increase Contrast** keeps the 4 pt tab and shows it in every style. The tint stays: by test it holds the text
  contrast below, so it needs no exception.
- **Contrast** (`MarkStyleTests`, over every mark, on every theme's ground and the plain card fills, light and dark): the
  card's muted text reads at 4.5:1 and its ink at 7:1 over the wash, and the mark's edge reads at 3:1 on the wash. The
  ceiling is about 14 percent in both appearances; 12 and 10 leave margin because the real card fill is translucent.
- **Older builds.** `ClipMark` is a raw string and a build that does not know a name keeps it as it is (ADR 0089): a record
  carrying `teal` decodes on this model and round-trips unchanged, and a name from a later version is kept
  (`ClipMarkTests`, `SyncMarkTests`, `BackupRecordModelsTests`). A build older than ten colors shows no mark for the new
  four and loses it only by editing that clip there.
- **Menus and rules.** Every Mark submenu (the Mac card and selection, the iPhone card and selection bar) lists the ten
  colors, then Remove Mark; the smart-collection "Mark is" editors list the same ten. VoiceOver says "marked teal".
- **Not on** the keyboard, AutoFill and widget tiles, which carry no mark (ADR 0089).

## Consequences
- A snapshot of every marked text card, and of the Appearance pane, changes; `make pictures` retakes the website's.
- A card draws one more fill layer when it is tinted; it is a flat color, not a material.

## Docs affected
- `decisions/README.md`; `README.md` ("What it does"); `docs/feature-reference.md`; `docs/guide/` (marks);
  `docs/design/website-shelf-spec.md`; `docs/design/ios-library.md`
