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

## Consequences
- A mark is private like a title: never in the clear on disk, never in a log.
- A person on an older build loses a mark by editing that clip there.

## Docs affected
- `decisions/README.md`; `docs/feature-reference.md`; `Sources/Core/Storage/CLAUDE.md`
