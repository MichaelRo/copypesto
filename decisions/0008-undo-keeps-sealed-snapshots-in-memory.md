# 0008. Undo and redo restore deletes and edits from sealed snapshots kept in memory

Status: Accepted

## Context
Deleting clips and collections used to be final: a mistaken Delete on a selection lost clips together with their pins,
notes and shortcuts. Clip data is sealed at rest and history can be wiped on purpose (ADR 0002), so undo must never
become a second place where plaintext or a deleted clip outlives a wipe, a lock or a quit. The shelf also has tight
latency and memory budgets (< 100 ms open, < 150 MB steady-state).

## Decision
1. **What can be undone:** every user-initiated mutation to a clip or collection: deleting clips or collections; editing
   clip text or properties (title, note, tags, color mark, collection, pin, paste shortcut, sensitivity choice, expiry,
   collection order); dragging a clip to a collection chip; creating, editing, duplicating and reordering collections
   (including smart rules); converting a clip to a snippet or editing a snippet in place (ADR 0016); and importing
   snippets, collection files or small libraries. Every mutation must go through `ClipEditor`, `CollectionStore` or
   `StorageService` (never a view calling `try? save()` or creating a second `StorageService`). ⌘Z undoes and ⇧⌘Z
   redoes in the shelf grid and an empty search field; active text fields keep their own undo, and Settings uses
   `EditMenuUndo`.
2. **Banner:** shelf deletes show a `ShelfBannerCapsule` ("Deleted 3 clips · Undo", ADR 0009) announced to VoiceOver;
   non-undoable deletes show no banner and state "This can't be undone" in the confirmation.
3. **In-memory sealed stack (`UndoHistory`):** capped at 20 entries and 16 MB (`UndoPolicy.maxEntries`, `maxHeldBytes`;
   oldest evicted first). Stores only the clip's existing sealed bytes (`ClipSnapshot`, including sealed
   `recognizedTextFile` counted toward the 16 MB cap), never plaintext, and never writes to disk.
4. **ID-based restore:** restoring re-inserts under the original clip id (not a soft-delete flag), removes any user
   tombstone (re-written on redo), and restores by id even when another clip holds the same text
   (`ClipSnapshot.textAlsoHeldBy` skips restore only if the id is back or a *new* post-delete copy holds the text,
   ADR 0016). A paste shortcut reassigned meanwhile stays with its new owner; colliding collection names restore with a
   numeric suffix.
5. **Field-by-field edits & learned rules:** edits undo field by field so background updates (counts, previews) remain
   intact; no-op edits record nothing. Undoing a sensitivity choice (Treat as Secret, Not a Secret, Mark as Sensitive,
   Always Cover Clips from App) also forgets the learned rule it taught; redo re-teaches it while learning is on
   (ADR 0003).
6. **Excluded from Undo (`UndoPolicy`):** self-expiring clips (burn after paste, kept password-manager credentials,
   ADR 0004), credentials, pending-analysis clips, clips over `maxClipBytes` (4 MB, checked via plain `byteSize`), and
   batches over `maxClipsPerEntry` (200 clips). Deleting a mixed batch of ≤ 200 clips keeps Undo snapshots for the
   holdable subset (`UndoPolicy.holdable`), and `ShelfDeleteConfirmation` reports how many clips can be undone; only
   batches over 200 clips or with zero holdable clips are non-undoable as a whole.
7. **Not undoable by design:** Clear History, Clear Everything, retention and clear-on-quit sweeps, backup restores,
   double-⌘C appends, pastes, and automatic background analysis (screening, link previews, vectors).
8. **Wipe invariant:** every path that wipes or locks history (`clearHistory`, `clearEverything`, key recovery, History
   Lock) calls `undoHistory.clear()` and dismisses any undo banner. Undo and redo are no-ops while locked.

## Consequences
- Deleted clips' sealed bytes remain in memory only until evicted, locked, wiped or quit.
- Any new `ClipboardItem` or `Pinboard` column must be copied by `ClipSnapshot` / `PinboardSnapshot`
  (`ClipDeleteUndoTests` fails otherwise).
- No undo work runs on ingest, search, scroll or shelf open; `make bench-undo` guards memory and latency
  (`docs/perf/undo-2026-10.md`).
- Tests: `ClipDeleteUndoTests`, `UndoPerformanceTests`, `UndoHistoryMemoryTests`, `SyncTextEditTests`.

## Docs affected
`AGENTS.md` (security invariant 7), `docs/guide/shortcuts.md`, `docs/guide/using-pesto.md`,
`docs/guide/privacy-and-security.md`, `docs/feature-reference.md`, `docs/perf/undo-2026-10.md`,
`Sources/Core/Storage/CLAUDE.md`, `Sources/Features/Overlay/CLAUDE.md`.
