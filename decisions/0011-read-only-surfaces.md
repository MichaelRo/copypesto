# 0011. Importers, `.pesto` collection files, the CLI and AppleScript are bounded surfaces that never bypass ingest or open the store directly

Status: Accepted

## Context
Users switching from other clipboard managers want to bring curated clips in, share collections with teammates as
`.pesto` files, and automate Pesto from scripts or the command line. External libraries and shared files are untrusted
input that may be huge, malformed or contain secrets; meanwhile, the SwiftData store is encrypted under a Keychain key
bound to the app's code identity and cannot be opened by a second process. Every import must therefore run in-app
through `StorageService.ingest`, and every external read surface must have an explicit, minimal plaintext contract.

## Decision
**Importers read copies read-only with strict bounds, then route through `PasteMigrator` → `StorageService.ingest`.**
- **Entry & consent:** Settings → Data → Import (the 11 `ImportSource` apps: Paste, Maccy, Alfred, CleanClip, PasteNow,
  CopyClip, PastePal, Pastebot, Clipy, Flycut, Unclutter, plus Other File and Snippets File). Choosing a file in the open panel is
  consent (app discovery uses LaunchServices only, never reading app data); `ProtectedAction` gates import when History
  Lock is on (ADR 0003). Never write clips around `StorageService.ingest`.
- **SQLite isolation & bounds:** readers copy the database and `-wal`/`-shm` into a `0700` temp directory, open with
  `SQLITE_OPEN_READONLY`, and delete the copy when done. A database must be a regular file; other files are read through
  `BoundedRegularFile` (no symlink, no pipe). Caps: 1 GB file, 50 MB/value, and `ClipboardAppRecords` (20,000 records,
  500 MB of payload) for a reader that holds a library in memory. A database gets a fixed budget of SQLite instructions
  (`BoundedSQLite`), so a crafted join ends as unreadable instead of running on. Names are cleaned and cut like those in
  a collection file. Excluded apps and concealed markers are skipped and counted (ADR 0004): a marker counts by being
  there, with an empty value or none, and an app that is gone is matched to the exclusion list by its name. Oversized
  items are skipped rather than aborting an import.
- **One rule for every app (`PasteImportPlanner`, `ImportCap.perImport`):** pinboards first (in order), then the newest
  history up to 20,000 clips and 1 GB of *imported* payload (not file size), filtered through
  `RetentionPruner.computeEvictions` so nothing is imported that the next cleanup removes. The sheet accounts for every
  clip before starting (`ImportLeftOut` names each reason), history is selected by default, and `LibraryImport` shows
  progress and Stop. What came in before a stop or a failure stays, as one Undo when small enough. A wipe of the history
  (Clear History, Clear Everything) stops a running import and waits for it, so nothing is written after the wipe. Clips
  already in Pesto are found by their time, except in a table whose times are all whole minutes, which prove nothing.
- **Never a stand-in:** a clip whose full content is gone is left out as `.missingFile`, and is never replaced by the
  preview the app kept. The one exception is the text of an older CleanClip library, which does not say whether it is
  whole. Clips the other app put there itself (tutorials, starter pasteboards) are left out as `.sample`.
- **Locks carry over:** a pinboard locked in Paste goes into a collection locked on this device (ADR 0003), never into
  an open one of the same name. The lock is set before the collection is saved, and a clip is in its collection from its
  first save on, so none is ever stored in the open.
- **Paste (`PasteLibrarySnapshot`, `PasteLibraryLayout`):** the layout is found by the tables in the file: Paste 7
  (`db.sqlite`, contents as a property list, LZFSE or DEFLATE) and the six layouts of Paste 4 and older (`Paste.db`,
  keyed archives). Paste 5 and 6 are unverified. Unpacking is bounded per clip (`BoundedDecompression`, 50 MB) and per
  import (1 GB). Streams 64 clips / 16 MB per batch in autorelease pools while draining background analysis. Reads Core
  Data's sibling `.<database>_SUPPORT/_EXTERNAL_DATA/<UUID>` external files read-only in place using strict UUID
  validation, `O_NOFOLLOW`, regular-file check, and descriptor sizing (`≤ 50 MB`).
- **Snippet files (`SnippetPackReader`):** 5 MB, 1,000 entries, 20,000 chars each; converts `{name}` placeholders.
  **Other File (`GenericFileReader`):** CSV/TSV/JSON/text up to 20 MB, 20,000 rows, 1M chars/clip, confirmed mapping.

**Shareable `.pesto` collection files (`net.copypesto.pesto.collection`, `public.data`).**
- Unencrypted by choice (save panel is consent; privacy guide states it): exports the version 2 JSON payload wrapped in
  a version 3 `PSTO` zlib-compressed binary envelope (`CollectionFileType.pack`/`unpack`, bounded streaming
  decompression up to 64 MB), while remaining backward-compatible with legacy v1/v2 plain JSON `.pesto`/`.json` files.
  Round-trips whole text/code/links/colors and supported raster/PDF pictures (PNG, TIFF, JPEG, HEIC, GIF, WebP, PDF
  validated via `CGPDFDocument`; **SVG excluded** due to external-reference risk in system SVG renderers). **File clips
  are never exported or imported** (paths leak local folders and point nowhere).
- **Secrets never exported:** clips with any sensitivity category, `credential`, `analysisPending`, or newly detected
  secrets are skipped and counted — never written even as masked previews.
- **Caps:** ≤ 1,000 clips, ≤ 4 MB per clip (`UndoPolicy.maxClipBytes`), ≤ 64 MB file, ≤ 50 MP per picture header.
- **Safe import (shelf chip menu, `+` context menu, Settings, or Finder/AirDrop double-click):** rejects files before
  onboarding/store-ready/key-ready; opens regular files only; generates fresh clip and collection ids; matches
  collections by sanitized name (max 100 chars, control/bidi stripped, smart collections imported as plain); routes
  through `StorageService.ingest` with current `timestamp` and `adoptFirstCopy` for original date (ADR 0007); warns on
  retention eviction; confirms Finder opens before honoring `ProtectedAction`; supports one Undo up to 200 clips.

**CLI (`pesto`) and AppleScript (`Pesto.sdef`).**
- **Last-item contract (`LastItemStore`):** app atomically writes `last-item.json` (`0600`) in `AppPaths.supportDirectory`
  after judgment with `id`, `preview`, `type`, `timestamp`, `sourceApp`. Never written for sensitive, covered, locked-
  collection or History-Locked clips; removed on lock, delete of that item, clear, wipe or key recovery. Documented
  plaintext exception (ADR 0002).
- **`pesto` CLI (`PestoCLI`):** `pesto copy [--concealed] <text|stdin>` writes the pasteboard (watcher captures unless
  `--concealed`); `pesto last [--json]` reads `last-item.json`; `pesto install` symlinks into `/usr/local/bin` or
  `~/.local/bin` replacing only symlinks. No search, paste or delete.
- **AppleScript:** requires `NSAppleScriptEnabled = true`, `OSAScriptingDefinition`, exact 8-char sdef codes, and
  `ScriptingContext` bridge (never `NSApp.delegate as? AppDelegate`, enforced by `DelegateCastTests`). Supports `copy
  item`, `get last item`, `search history` (newest 200, max 20), `paste item`, `list collections`, `clear history`
  (always confirmed). Returns nothing while locked or before launch completes (`historyIsAccessible`) and excludes locked
  collections (ADR 0003).

## Consequences
- Re-importing is idempotent; no importer writes back to another app or bypasses encryption/masking.
- Scripts and CLI never bypass History Lock, locked collections or secret masking.
- Tests: `PasteLibraryReaderTests`, `PasteImportPlanTests`, `PasteImportStreamingTests`, `PasteMigratorTests`,
  `ClipboardAppReadersTests`, `ImportSampleLibraryTests` (scrubbed libraries written by the real apps),
  `ImportBoundsTests`, `BoundedDecompressionTests`, `LibraryImportTests`, `GenericFileReaderTests`, `CollectionFileV2Tests`, `CollectionFileSafetyTests`,
  `CollectionFileTypeTests`, `LastItemStoreTests`, `CLIInstallTests`, `DelegateCastTests`.

## Docs affected
`docs/guide/moving-from.md`, `docs/guide/automation.md`, `docs/guide/privacy-and-security.md`, `docs/guide/using-pesto.md`,
`docs/guide/settings.md`, `docs/feature-reference.md`, `AGENTS.md`.
