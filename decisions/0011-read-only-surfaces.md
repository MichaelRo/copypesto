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
  `SQLITE_OPEN_READONLY`, and delete the copy when done. General cap: 1 GB file, 20,000 records, 50 MB/value. Excluded
  apps and concealed markers are skipped and counted (ADR 0004). Oversized items are skipped rather than aborting an
  import.
- **Paste streaming import (`PasteLibrarySnapshot`, `ImportCap.paste`):** keeps pinboards first (pinned, in order) and
  then newest history up to 20,000 clips and 1 GB of *imported* payload (not file size), filtered through
  `RetentionPruner.computeEvictions` so retention won't immediately evict imported clips, and previewed before starting
  with exact accounting. Streams 64 clips / 16 MB per batch in autorelease pools while draining background analysis.
  Reads Core Data's sibling `.Paste_SUPPORT/_EXTERNAL_DATA/<UUID>` external files read-only in place using strict UUID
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
  `ClipboardAppReadersTests`, `GenericFileReaderTests`, `CollectionFileV2Tests`, `CollectionFileSafetyTests`,
  `CollectionFileTypeTests`, `LastItemStoreTests`, `CLIInstallTests`, `DelegateCastTests`.

## Docs affected
`docs/guide/moving-from.md`, `docs/guide/automation.md`, `docs/guide/privacy-and-security.md`, `docs/guide/using-pesto.md`,
`docs/guide/settings.md`, `docs/feature-reference.md`, `AGENTS.md`.
