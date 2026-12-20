# Performance budgets: baselines and what enforces them (2026-10-04)

The budgets are in `AGENTS.md`. Each row says what measures it, the baseline on a developer Mac (an M-series MacBook
Pro, macOS 27), and where it fails. Assertions run on a developer Mac only (`RunEnvironment.isCI`); CI shared runners
are about twice as slow, so there the tests only measure.

| Budget | Enforced by | Baseline | Fails when |
|---|---|---|---|
| Overlay open to first paint under 100 ms | `OverlayPerformanceTests` (the window's show, flush and hide); `make bench-latency open` (the real show, after a copy made while it was closed) | 43 ms synchronous; 61 to 64 ms to commit after a copy (2026-10-22, three runs, medians; it was 124 to 165 ms while every show started a retention sweep, P-01, and 222 ms before the history was followed while hidden; the first show of a run was 330 ms, over the budget on its own, and is 85.8 ms median since the hidden shelf is laid out five seconds after launch (2026-11-12, `scripts/bench-first-open.sh`, five launches a side: 221.6 ms cold; a gate step); 32 ms on 2026-10-10 and 46 ms with the sweep deleted in the review's experiment) | the show path takes 100 ms or more |
| Memory steady-state under 150 MB | `scripts/check-memory-budget.sh [budget] [open or closed]` (a step of `scripts/verify.sh`), on a Profile build over the 5,000-clip history, 20 s after opening | **69–70 MB** shelf open (2026-10-22, with `MallocLargeCache=0` applied by the script, P-02; 88–99 MB before it did), 52 MB closed (history held from launch), peak 172 MB while opening | the footprint is 150 MB or more |
| Memory over 300 large pictures scrolled to the end under 150 MB (P-06) | `scripts/check-memory-budget.sh 150 pictures` (a step of `scripts/verify.sh`; the `pictures` seed, then the `walkShelfToEnd` command draws every card once) | **125 MB** (2026-10-23, two runs of the same figure on the 70 MB text baseline) after the thumbnail cache's byte limit went from 96 to 48 MB (`ThumbnailCacheTests`); 175 MB before | the footprint is 150 MB or more |
| Shelf open under 100 ms, after a copy made while it was closed (P-01) | `ShelfOpenLatencyTests` (a step of the gate, Debug build, 5 opens over 5,000 clips); `make bench-latency open` (Profile build, real hotkey path; by hand) | Debug median 92 ms, first open of a launch 368 ms (2026-10-23); the bench measured 124 ms before the sweep left the open path (P-01) | the Debug median is 150 ms or more; the bench is 100 ms or more |
| Memory after long copies under 150 MB | `make bench-latency memory` (200 x 1 MB texts and 50 screenshots, shelf open); `LongCopyMemoryTests` (opt in with `TEST_RUNNER_PESTO_LONG_COPY_MEMORY=1`, 2 minutes) | **79 to 80 MB** after, peak 176 MB (2026-10-22, `MallocLargeCache=0` applied by the script; 131 to 134 MB without it, 215 MB before the large-block cache was turned off through `LSEnvironment` in `Info.plist`) | the footprint after is 150 MB or more |
| Memory of the history in a fetch | `HistoryMemoryTests` | a 5,000-item fetch adds 18 MB (2026-10-22, now printed as a `PERF` line) | it adds 40 MB or more |
| Watcher CPU under 0.5% idle | `WatcherPerformanceTests` (process CPU over four 3 s windows, the quietest counts; watcher at its fixed 200 ms on an idle pasteboard) | 0.42% in the full suite, 0.25% alone | the quietest window is 0.5% or more |
| Ingest, text-like clips, over a 5,000-clip store | `CopyLatencyPerformanceTests` (also `IngestPipelinePerformanceTests`, empty store, 50 ms) | 2 to 3 ms | 50 ms or more |
| Ingest, picture, GIF, 5 MB text (when the clip is on the shelf) | `CopyLatencyPerformanceTests` | picture 205 to 225 ms, GIF 9 ms, 5 MB text 61 ms (728, 424 and 433 ms before ADR 0006) | a picture 400 ms, a GIF 100 ms or a large text 200 ms or more |
| Ingest, full-screen 5K screenshot (5120×2880) | `CopyLatencyPerformanceTests.fullScreenScreenshot_ingestsUnder200ms` (three unlike screenshots) and `lookalikeScreenshot_ingestsUnder200ms` (six of one window, one line changed); both local only | 2026-11-26, debug, four runs, after ADR 0002 (the 8×8 hash and the fingerprint taken side by side): an unlike new card 42 to 53 ms (38 to 45 ms before; 73 to 82 ms with the passes in turn), a lookalike new card 40 to 52 ms (262 to 620 ms on the same pictures with the ruling-out switched off). In the running app (`scripts/bench-latency.sh copy`, optimized build, 2026-11-26, one run per build, median of 7 copies): 5K noise screenshots copy to card 155 ms against 521 ms before; real 3024×1962 window screenshots, added to the benchmark for that run only, 88 ms against 203 ms. **Not in budget:** a copy of the same pixels in another file, 209 to 216 ms (the new picture and its match are decoded in full); TIFF lookalikes; and lookalikes saved before ADR 0002 or before a system update until 5 newer ones replace them | the median of the unlike cards, or any lookalike new card, 200 ms or more |
| Search keystroke over 5,000 clips under 4 ms | `LargeHistoryPerformanceTests` (the history index with the lookup of the clips that pass) | 1.3 ms in the Debug test host, 0.2 ms optimised (79 ms before ADR 0007) | 4 ms or more |
| Writing a clip to the pasteboard | `PasteWritePerformanceTests` | 0.1 to 1.5 ms every kind, 13 to 26 ms for pictures writing dual PNG+TIFF flavors | 5 ms, 20 ms for large text, or 35 ms for pictures with companion flavors |
| Hover card build | `HoverCardPerformanceTests` | 4 to 11 ms, +2.8 MB over 50 opens | 30 ms, or +40 MB |
| Paste, key press to clip in the target app | `make bench-latency paste` (fails over budget; a dropped paste is a row with no arrival) | text 151 ms, other kinds 173 to 188 ms, 5 MB text 634 ms of which 450 ms is the target's own layout (776, 790 and 1,228 ms before ADR 0009) | 300 ms for a kind, 900 ms for the large clip, or any paste that never arrives |
| Copy to card on the shelf | `make bench-latency copy` | text 54 ms, link 86 ms, picture 108 ms, GIF 45 ms, 5 MB text 185 ms (308, 301, 820, 749 and 782 ms before ADRs 0007, 0006) | 200 ms for a kind, 400 ms for the large clip |
| Hover card, pointer rest to visible | `make bench-latency hover` | 306 to 320 ms, of which 400 ms of dwell is by design and counted from before the pointer rests | 600 ms |
| 60 fps scroll over 5,000 clips | `make bench-scroll` (needs an unlocked Mac, real scroll events and Accessibility for the terminal, so it is not part of the gate); `scripts/profile-scroll/check-budget.py` fails a run far worse than the baseline | large (5,000 text): 25 to 33 hitches, 375 to 492 ms; mixed (1,200 with pictures): 29 to 39 hitches, 475 to 808 ms; pictures (300 large pictures only, `make bench-scroll`, 2026-10-23): 39 hitches, 575 to 592 ms with the 48 MB thumbnail cache and with the old 96 MB one; median frame 16.1 ms (2026-10-22, four runs, a helper that really scrolls: 5,700 points of travel; the 2026-10-02 code measures the same, so this is not a regression). The 2026-10-01 figures (3 / 25 and 6 / 50) were taken when the helper's events did not move the shelf (`docs/reviews/performance.md`, P-06) | a run shows more than twice the baseline hitches or hitch time, with a floor of 20 hitches or 200 ms, or the shelf travels under 300 points |
| Undo and redo over a 5,000-clip store | `make bench-undo` (`UndoPerformanceTests`, `UndoHistoryMemoryTests`); numbers in `undo-2026-10.md` | to be recorded on a Mac | recording a 200-clip delete adds 100 ms, a restore takes 100 ms, one edit adds 5 ms, a 200-clip reorder takes 100 ms, the stack outgrows its 16 MB |
| Sync cost (copy, first send and receive, idle pass) | `SyncPerformanceTests` (`PESTO_SYNC_PERF_CLIPS`); numbers in `sync-2026-10.md` | copy 2.55 ms off and 3.5 ms on; idle pass 1.5 ms every 30 s | a copy 50 ms or more, an idle pass 100 ms or more |
| Backup write | `BackupWritePerformanceTests` (`PESTO_BACKUP_CLIPS` for the large case) | 2,000 clips 0.26 s, 20,000 clips 2.8 s (7,100 clips a second); memory grows 4 KB a clip, SQLite's page cache while the store is read (a context per page changed nothing) | memory over 20 MB plus 6 KB a clip |
| Restore of a large backup | `BackupRestorePerformanceTests` (`PESTO_RESTORE_CLIPS=20000` for the large case) | 20,000 clips in 65 s; 2,000 in 5 s | never asserted: measured, see ADR 0010 |
| iOS Quick-Insert targeted clip removal | `MobileQuickInsertTests` / `QuickInsertAndInboxHardeningTests` (removes expired or deleted IDs without rebuilding all 80 clips) | 2026-12-20 (`ce816ac5` follow-up): single-file rewrite under 5 ms (no thumbnail re-decode) | full 80-clip rebuild on single-clip removal |
| iOS keyboard search per keystroke | `KeyboardMenuTests` / `KeyboardSearchIndex` (pre-folded rows, prefix/substring scan) | 2026-12-20 (`ce816ac5` follow-up): sub-millisecond over 80 Quick-Insert clips | > 10 ms per letter |

## 2026-12-20 hardware re-measurement (`ce816ac5`)

Re-measured on developer Mac (M-series MacBook Pro, macOS 27.3) after December 2026 hardening:
- Memory steady-state (5,000-clip large history, shelf open): **83 MB** (budget 150 MB).
- Memory over pictures history: **89 MB** (budget 150 MB).
- Warm first shelf open: median **60.4 ms** (min 54.7 ms, max 74.5 ms; budget < 100 ms).
- `scripts/bench-shelf.sh` (`imported` seed): **PASS (`budget: ok`)** — `benchArrowSteps` `focusMove p95` **27.56 ms** (limit 35), `GridView` **1.0** (limit 1.5), `ClipboardCard` **3.0** (limit 5); `benchArrowHold` `p95` **19.76 ms** (limit 35), `ClipboardCard` **3.5** (limit 6); `benchCycleCollections` `p50` **41.49 ms** (limit 80), `p95` **54.74 ms** (limit 100); `benchCycleHold` `p95` **17.25 ms** (limit 50).
- `make bench-undo`: **PASS** (15.2 MB / 16 MB budget); `make bench-sync` (5,000 clips): **PASS**.
- Pass `PESTO_BENCH_FULL_ANALYSIS=1` to UI-test benchmarks when measuring OCR and barcode analysis cost alongside ingest.

## Benchmark workflow

The GitHub Benchmarks workflow measures the 5,000-item history fetch and applies the 80 MB CI budget in its
report. Hosted tests still assert that all 5,000 items were fetched.

The shelf-open footprint and 30-second app idle CPU measurements use a Profile build in a logged-in macOS
desktop session. Run `make bench-ci` on an unlocked developer Mac. GitHub Actions uses the `xcode-27` runner
and requires both measurements by default. Set `PESTO_BENCH_PROFILE_RUNNER` to use a different trusted runner
launched by its logged-in desktop user. A manual run with `profile=false` omits the two desktop measurements.
Desktop runs fail if the session check or either measurement fails.

## What the memory measurement found

Opening the shelf over 5,000 clips took the app from 41 MB to a peak of 410 MB and left it at 220 MB for as long as it
ran, 141 MB of which was freed buffers the allocator kept (`vmmap` showed "Malloc Large (empty)" regions of 4, 4, 8, 16,
32 and 64 MB, twice: a buffer that doubles as it grows).

The cause was resolving a source app's icon. `SourceAppResolver` made the thumbnail and the dominant colour from
`NSImage.tiffRepresentation`, which encodes every size an app icon holds: 64 MB per icon, done twice, the first time the
shelf showed each app, inside a SwiftUI `body`. A history from a handful of apps was enough. `SourceIconMemoryTests`
resolved five icons and grew resident memory by 1.9 GB (Debug build); the icon is now drawn once at 96 pixels, and the
same five icons cost under 24 MB. Opening the shelf now peaks at 172 MB and settles at 70 MB.

`malloc_zone_pressure_relief` does not return those freed blocks on macOS 27, and `MallocLargeCache=0` does but is an
undocumented setting, so the fix is not to build the buffers.

## What the 2026-10-10 review changed

Footprint after long copies was dominated by
libmalloc keeping the large buffers of picture decodes (+110 MB); `MallocLargeCache=0` in `LSEnvironment` returns them at
once (the earlier note that this was "undocumented, so the fix is not to build the buffers" stands as the first choice, but the
buffers come from ImageIO and Vision, which Pesto does not control). Check once by hand that a LaunchServices launch carries
it: `ps eww <pid> | tr ' ' '\n' | grep Malloc`.

