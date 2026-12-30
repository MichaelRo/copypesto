# 0007. Clips live in a light item and a sealed blob inside PestoCore, one observable history store feeds the shelf, collections keep a clip's place, and Core is a one-way graph

Status: Accepted

## Context
A clip can carry megabytes of payload; a grid query must never load it. History must stay portable through encrypted
backups (ADR 0010) and sync (ADR 0017), fast at 5,000+ clips (< 4 ms search keystroke), and safe across concurrent
migrations and saves. Meanwhile, pasting a clip should bump it to the top of All history without scrambling the order of
a regular collection the person relies on.

## Decision
**Two models per clip.** `ClipboardItem` holds shelf metadata; `ClipboardBlob` holds the ciphertext payload with
`@Attribute(.externalStorage)` and `@Relationship(deleteRule: .cascade)` (ADR 0002). List queries select items only and
never traverse `blob`.

**Collections & ordering.** Collections are `Pinboard` rows (UI name "Collection"; `ClipCollection` typealias; scalar
`ClipboardItem.collectionID` column `pinboardID` for clean backup/sync portability; `pesto://pinboard` kept as a
deprecated alias). Smart collections store typed rules (`SmartCollectionPredicate`, version 1 or 2, never raw
`NSPredicate` format strings).
- `timestamp` means **last used** (orders All history, search and smart collections).
- `ItemMetadata.copiedAt` (sealed, written lazily on first use via `ClipboardItem.bringToFront(at:)`; never bare
  `item.timestamp = …`, enforced by `TimestampWritersTests`) means **first copied**. Regular collections order unplaced
  clips by `copiedAt` newest first, followed by manually placed clips in `collectionOrder` (`CollectionOrder.sorted`),
  so newly added clips always appear at the top and pasting a clip never reorders its collection. Cards display `timestamp` (last used) consistently across All history and collections (`CardAge`),
  while detail views show `copiedAt`. Sync (`SyncCuration.copiedAt`,
  earliest wins via `adoptFirstCopy`) and backups (`copiedAt` + `collectionOrder`) preserve it.

**Storage engine in `PestoCore` (`Storage/Models`).**
- Whole-history passes use `StorageService.forEachClip` (pages of 50, actor yield between pages, per-page rollback).
- Every save uses `saveOrRollback()`; direct `modelContext.save()` fails `StorageSaveTests`.
- Preview sealing fails closed (`try`, never `try?`).
- Schema is `PestoSchemaV1` under `PestoMigrationPlan`; additive attributes with defaults need no stage, while renames,
  type changes, new uniqueness rules or `#Index` require a versioned migration stage and an on-disk store test. Pesto
  intentionally avoids `#Index`.

**App state & `HistoryStore`.** `AppState` is `@Observable` (non-view state `@ObservationIgnored`). `HistoryStore` is
the sole reader for the shelf and floating window: prefetched at launch, updated incrementally via `ModelSaveObserver`
(observing `ModelContext.didSave` off-main and hopping asynchronously to avoid deadlocks; full reload above 200 changes
or memory pressure). No view holds an unbounded `@Query` (`UnboundedQueryTests`). `HistoryIndex` keeps plain-value
`HistoryRow` entries with folded search text built in 250-row slices (4 ms apart) in memory only, dropped on History
Lock or clear (`HistoryStore.dropSearchText`).

**One-way `PestoCore` directory graph.** Enforced by `CoreDirectoryCycleTests` (no cycles, and no new edges between
existing directories; splitting a large directory into a focused subject directory whose outgoing edges are a subset of
its parent's is allowed): `Model` imports nothing; `Runtime`, `Imaging` and `Predicate` sit on `Model`; `Crypto` and
`Backup` on `Runtime`; `AI` on `Imaging` and `Runtime`; `Sync` on `Crypto` and `Runtime`; `Pasteboard` on `Imaging` and
`Runtime`; `Search` on `AI`; `Intelligence` on `Predicate`; `Storage` above all of those except `Intelligence`; `Paste`
on `Storage`, `Pasteboard` and `Runtime`; `Security` on `Storage` and `Runtime`; `Import` on `Storage`, `Paste`,
`Pasteboard`, `Crypto` and `Runtime`; `Seeding` on `Pasteboard` and `Runtime`. `Core/` never imports `SwiftUI`,
`Features/` never flows back to `Core/`, and `Shared/` imports neither (`ModuleBoundaryTests`).

## Amendment (2026-12)
- **Splitting catch-all directories.** Clarified the directory-graph rule above: the invariant is **acyclic graph + no
  new edge between existing directories**. Splitting a catch-all directory (`Core/Paste`, `Core/Runtime`) into a focused
  subject directory (e.g. `Core/TextTools`, `Core/Appearance`, `Core/Snippets`, `Core/QuickInsert`) whose outgoing edges
  are a subset of its parent's is permitted.
- **Extension-member coverage.** `CoreDependencyScan` now also detects cross-directory calls to non-private members
  declared in extensions on external/system types (`Data`, `String`, `UserDefaults`, etc.) and flags duplicate top-level
  type names across Core directories instead of skipping them silently. `Data+SHA256Hex.swift` moved from `Core/Storage`
  to `Core/Model` so `Pasteboard` and `Seeding` do not depend back on `Storage`.

## Consequences
- Two models stay in step; every payload access goes through sealed blobs.
- Keystroke filtering over 5,000 clips runs in ~0.2–1 ms (budget 4 ms) using ~3 MB in memory.
- Any new shelf filter field requires a `HistoryRow` field and `HistoryIndexParityTests` coverage.
- First use of a clip seals `copiedAt` with zero capture-time overhead and no new plaintext column.
- Tests: `CoreDirectoryCycleTests`, `ModuleBoundaryTests`, `TimestampWritersTests`, `StorageSaveTests`,
  `UnboundedQueryTests`, `LaunchMigrationPagingTests`, `PreviewSealingFailsClosedTests`, `HistoryStoreTests`,
  `HistoryIndexTests`, `HistoryIndexParityTests`, `CollectionOrderTests`.

## Docs affected
`AGENTS.md` (module boundaries, `bringToFront` pitfall), `Sources/Core/Storage/CLAUDE.md`, `docs/development.md`,
`docs/guide/using-pesto.md`, `docs/guide/settings.md`.
