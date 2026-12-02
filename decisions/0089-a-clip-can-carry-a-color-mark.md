# 0089. A clip can carry a color mark

Status: Accepted (owner, 2026-12-02, backlog: clip card color marking).

## Context
- Tags and collections sort clips by what they are about; neither is a quick, visible flag a person can scan for
  ("the one I still have to send", "the urgent ones"). Finder and Mail answer the same need with a handful of named
  colors.
- A mark has to survive what a title and a note survive (sync, backup, Undo) without a new store column: the store has
  never migrated (ADR 0002).
- Six colors fit the card's chrome and are what a person can tell apart at a glance; meaning stays with the person, so
  the colors are named by color (Red, Orange, Yellow, Green, Blue, Purple), not by a role Pesto chose.

## Decision
- **One mark per clip, `ItemMetadata.mark`** (`ClipMark`, Core/Model), sealed with the title and note. Stored by its
  name (`red` … `purple`); a name is never renamed. A name this version does not know (one a later version adds) is
  kept as it is, so an edit here never drops it, and is not drawn.
- **It travels with the clip's curation**: `SyncCuration.mark` and `BackupItemMetadata.mark`, both optional, so an old
  log or file reads as unmarked. The sync fingerprint adds the mark only when one is set, so turning this version on
  republishes nothing. A build older than this one that edits a marked clip publishes it without the mark.
- **A change is one Undo step**, as a title is (`ClipField.mark`, "Undo Change Mark"); marking a selection is one step
  for all of it.
- **A smart collection can match it**: "Mark is / is not" a color, and "Marked with any color / with no color"
  (`PredicateRule.Field.mark`, `.isMarked`), on the Mac and in the iOS editor. A shelf filter refreshes when a mark
  changes (`HistoryRow.mark`).
- **A card shows it twice, each for its own job** (owner, 2026-12-02, chosen on the design board over a dot in the top
  corner and a dot alone, after two design reviews): a **tab** 28 × 3 pt flush with the card's top edge, 12 pt in from
  its leading corner, for finding marked clips along a row; and a **dot** of 10 pt ringed 1.25 pt in the ground under
  it, in the line of facts after the age and before the pin, for telling the colors apart up close. On a picture or a
  color the tab keeps a line of the card's ground around it and the dot sits on the pill or is ringed in the fill's
  ink. Rejected: a glow in the mark's color (the foot glow is the source app's, ADR 0068, and is off under Increase
  Contrast), a header band (ADR 0044 took the header away), a tinted card or border (no red, purple or blue grounds;
  a border is the focus ring's).
- **Colors** (light / dark): Red C90D23 / FF7979, Orange C26300 / FFA14B, Yellow EEDA37 with a 6B5E00 edge / F7E04F,
  Green 368705 / 66D45C, Blue 1A73D5 / 5ABDF2, Purple 852FBC / C583F3 (`ClipMarkStyle`). Each reads at 3:1 on every
  theme's ground (WCAG 1.4.11, `ClipMarkStyleTests`); no yellow can on a light ground, so light Yellow carries its edge.
- **Without color**: under Differentiate Without Color the dot becomes a shape (circle, triangle, square, diamond,
  hexagon, star) and never gives way on a narrow card; otherwise it is the first thing to go there, since the tab still
  says the color. Increase Contrast makes the tab 4 pt and the dot 11 pt. VoiceOver says "marked red" in the card's
  value.
- **A covered card keeps its mark** (an exception to ADR 0028's list of what a cover shows): the mark is the person's
  own label, it says nothing of what the clip holds, and it is the one way to tell covered cards apart. `CoverFacts`
  carries it; nothing else is added.
- **Where**: the Mac shelf and the iOS library, with a Mark menu (six colors and Remove Mark) on a card; on the Mac it
  marks the selection the card is part of. Not on the keyboard and AutoFill cards or the widgets, which carry no mark.

## Consequences
- A mark is private like a title: never in the clear on disk, never in a log.
- A person on an older build loses a mark by editing that clip there.

## Docs affected
- `decisions/README.md`; `README.md` ("What it does"); `docs/feature-reference.md`; `docs/guide/` (marks and the smart
  rule); `docs/guide/privacy.md` (a mark is sealed and synced, and shows on a covered card);
  `docs/design/website-shelf-spec.md`; `docs/design/ios-library.md`; `Sources/Core/Storage/CLAUDE.md`
