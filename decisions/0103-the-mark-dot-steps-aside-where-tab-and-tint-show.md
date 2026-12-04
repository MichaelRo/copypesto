# 0103. The mark dot steps aside where the tab and the tint both show

Status: Accepted (owner, 2026-12-03, design board "Pick: December 3", the recommended option)

Amends ADR 0095 (mark style). The tab, the tint, the colors and their shapes are unchanged.

## Context
ADR 0095 drew the dot on every marked card. On a text card in the default style, Both, the tab and the wash already say the color, so the dot said it a third time and took a place in the line of facts. The owner found it busy. A picture, a color, a covered card and a selected card take no wash, so there the dot is one of only two signs.

## Decision
- **Rule** (`MarkStyle.decide`): `showsDot = differentiateWithoutColor || !(showsTab && showsTint)`.
- In Both, a plain text card shows the tab and the wash and no dot. With Increase Contrast, Tint also shows the tab, so it drops the dot as well.
- **The dot stays wherever the wash is missing:** in Tab, on a picture, a GIF, a color, a link with its picture, a covered card and a selected card. It also stays in Tint without Increase Contrast, where the wash is the only other sign.
- **Under Differentiate Without Color the dot always shows.** Its shape is the one part of a mark that does not rely on color.
- **Both platforms read one rule.** The Mac's line of facts and the iPhone and iPad foot line take it from `MarkStyle`; on iOS through `cardShowsMarkDot`. A covered face always keeps its dot, because a covered card takes no wash.
- VoiceOver still says "marked red" on every marked card. The spoken mark never depended on the dot.

## Consequences
- A tinted text card has one sign fewer in its line of facts, and its source and age get the room.
- Tested:
  - `MarkStyleTests`: the rule over every style, kind, selection, cover, Increase Contrast and Differentiate Without Color.
  - `CardFaceTests`: the iPhone foot line draws no dot when the card says so. The test was checked against a planted defect.
  - Mac snapshots:
    - `test_markedTextCard_inEachStyle`: Both has no dot.
    - `test_markedPinnedTextCard_hasATabAndADotBeforeThePin`, now drawn in Tab, keeps the dot before the pin.
    - `test_markedNarrowCard_withoutColor_keepsTheShape`, in Both, keeps the shape.
- Not measured: how quickly people find a marked card on a real shelf without the dot. That is a hand check.

## Docs affected
- `README.md`, `docs/guide/using-pesto.md`, `docs/feature-reference.md`
- `docs/design/ios-library.md`, `docs/design/website-shelf-spec.md`
- `decisions/README.md`
