# Pesto Smoothness, Keyboard & Performance Action Plan (v1.14.0 Baseline)

**Date:** 2026-12-29
**Baseline Commit / PR:** `copypesto#541` (`feat/ios-device-smoothness-bench`, built atop `v1.14.0`)
**Review Status:** Independently audited by 4 fresh-eyes domain specialists (Apple Swift 6 & SwiftUI/AG, CoreAnimation/Metal/ProMotion GPU, Scalability/Storage/Systems, and Security/Privacy/Contrarian Perf) against the live codebase and raw `.build/` Instruments logs.
**Hardware Measured:**
- **iPhone:** Physical iPhone 16 Pro (`A18 Pro`, `iOS 27.3`, ProMotion `120 Hz`, `Profile -O`, isolated `-UITestMode` + auto-expiring `bench-quick-insert/` sandbox)
- **Mac:** Apple Silicon developer Mac (`macOS 27.3`, `Profile -O`, isolated `-UITestMode`)
- **Library:** `RealisticSeed` (**1,200 realistic power-user clips** spanning every v1.14.0 card face — 10 picture aspect/transparency/OCR/secret archetypes, 6 multi-frame GIF variants, 12 link providers with OG imagery, 20 KB logs & minified JSON, RTL Hebrew/Arabic + mixed bidi, Markdown, 24-row tables, pinned snippets with `fieldMemory`, Luhn credit cards, UPS/USPS tracking, US addresses, JWT/SSH/SSN/concealed credentials, all 10 `FileVisualFamily` motifs & stacks, all 10 `ClipMark`s, 6 manual + 3 smart + 1 locked collection, 13 Mac source apps) plus **5,000-clip** live search benchmarks.

> **Goal of this document:** Record every honest real-hardware baseline number across macOS, iOS, and the real `PestoKeyboard.appex` process, explain **why** each metric is where it is today (separating real production bottlenecks from benchmark observer effects), and provide a concrete, security-vetted playbook showing **how to improve every single measured metric** without weakening any encryption, History Lock, XPC isolation, or zero-telemetry invariant.

---

## 1. Executive Summary — Top 7 Highest-Leverage Wins

| Rank | Surface | Measured Baseline | Target | Verified Root Cause (Code-Cited) |
|---|---|---|---|---|
| **P0** | iOS / Mac Core | Deterministic `SIGTRAP` crash under concurrent delete vs snapshot read | **0 crashes** | `QuickInsertSelection`, `WidgetSnapshotKeeper`, `ThumbnailService`, `ClipContent`, & sidecar stores read unserialized `ModelContext`s without prefetching `\.blob` while `StorageService` deletes rows. Fix via **Two-Phase synchronous DTO split** (zero `@MainActor` wait, zero 505 ms work on `StorageService`'s `@ModelActor`). |
| **P1-A** | iOS & Mac RAM + Thumbnail CPU | iOS **`174–205.6 MB`** peak; Mac **`151 MB` + `32 MB` XPC = `183 MB`** (> 150 MB budget) | iOS **`< 140 MB`**; Mac **`< 115 MB`** main / **`< 140 MB`** total | **`ThumbnailCache.swift:45` undercounts `@3x` iOS bitmaps by 9× (and Retina wide-gamut Mac by up to 8×)** because it measures `size.width * size.height * 4` in *points* instead of `cgImage.bytesPerRow * cgImage.height` — allowing ~100–288 MB inside a nominal `32 MB` cap! Plus iOS double-work **PNG encode→decode** (`ClipThumbnail.swift:158` + `MediaDecodeBackend.swift:81`) burning 40–60% of thumbnail CPU, and `PestoImageDecoder.xpc` never disconnecting idle connections or wrapping work in `autoreleasepool`. |
| **P1-B** | macOS Trackpad Scroll & Collection Switch | **499–937 hitches** (inflated by sync `FileHandle.write()` observer effect), p95 **43.6–55.5 ms**, Collection Switch **94 ms** (`53.2% AG::Subgraph::update`) | **< 25 hitches**, p95 **`< 16.7 ms`**, Collection Switch **`< 35 ms`** | Monolithic ~70-deep `ClipboardCard.Body` (`6` `@AppStorage` KVO observers/card, `3` `.popover`s, `13` `.onChange`s), triple `GridView.body` rebuild per collection switch, `ViewThatFits` on `metaLine`, `.shadow` after overlays, live GPU `.blur(radius: 14)`, 60 Hz software `NSView.draw` GIFs (`rgba64_image_mark`), unquantized 120 Hz `ShelfScrollTrigger.onScrollGeometryChange`, smart collection `"Code"` blob-faulting/FIFO thrash (`PredicateRuleSet.swift:106–124`), and uncached `NSWorkspace` lookups in `AppChipsRow.swift:49–52`. |
| **P1-C** | iOS ProMotion 120 Hz Scroll | **31.59 ms/s** decel (Light, median `26.70`), **23.78 ms/s** (Dark, `+4.1%` CPU), **47.5 ms/s** drag (Deep) | **`< 5 ms/s`** decel & drag, **`115+ fps`** | `LibraryGrid` binds `@State position` to `.scrollPosition` (rebuilds whole grid on every row crossing), `ViewThatFits` on **every iOS/Keyboard card** (`CardFootLineView.swift:58–61`), `.onScrollVisibilityChange` attached to 100% of cards (`ClipCard.swift:173`), live GPU `.blur(radius: 14)` + `.drawingGroup`, `@MainActor` `SHA256` + `UIImage(data:)` in `ItemFootLineView`, and Light-only `.shadow` on custom `Path`s in `FileSpecimenIcon.swift`. |
| **P1-D** | Real `PestoKeyboard.appex` Launch | **534 ms** cold `.appex` spawn; **26.8 ms** warm open; **+4.4 MB** growth over 3 opens | **`< 220 ms`** cold, **`< 12 ms`** warm, **0 MB** leak | Cold spawn links monolithic `PestoCoreFramework` + `InboxItemReader.swift` (`Pesto.yml:469`), forcing `dyld` to eagerly load `SwiftData`, `CoreData`, `Vision`, `NaturalLanguage`, `FoundationModels`, `AVFoundation`, `LocalAuthentication`, `CoreSpotlight`! Plus `predecode6` blocking `commitOpened`, `SealedFileEnvelope.open` double-copies, 3× Darwin notification reload storm, and `UIHostingController` not detached in `viewDidDisappear` (retaining `@State loadedGIF` up to 6 MB). |
| **P1-E** | macOS Right-Click Clip Menu | **`74.18 ms`** cold / **`21.81 ms`** warm (`json_512KB`); **`5.53 ms+`** `@MainActor` PNG decrypt on `menuWillOpen` | **`< 8 ms`** all cards, **`0 ms`** hover/open block | `StructuredPaste.offered` runs **twice** synchronously (`Paste As` + `Copy As`), `buildBarcodeItems` faults & decrypts multi-MB images on `@MainActor` in `menuWillOpen`, synchronous `NSDataDetector` / `AIAvailability` / `FileManager.fileExists`, and custom `MarkDotsMenuItemView` hover relayout. |
| **P1-F** | Cross-Surface Write Storm & iOS Memory Spikes | QuickInsert build **`505.5 ms`** (`771 KB`) + Widget **`88.9 ms`** (`144 KB`); iOS Delete+Undo **`205.6 MB`**; Warm Resume **`+6.2 MB/cycle`** | QuickInsert **`< 60 ms`** cold / **`< 10 ms`** warm; iOS **`< 150 MB`**, **`0 MB`** drift | `SensitiveContentDetector.detectAnywhere(in:)` (`SensitiveContentDetector.swift:143–154`) splits every clip up to 32 KB (OCR 100 KB) by line AND word, running **~500,000 ICU regex calls single-threaded** (bypassing `cleanTextCache` for image OCR!). Delete+Undo calls `StorageCachePurge.clearPlaintextMemos()` on a 1-clip mutation + fires un-debounced 4-context rewrites; Warm Resume triple-fires `QuickInsert` across `.inactive`/`.background`/`.active` and drops+reloads `SimilarityIndex`. |

---

## 2. Critical Corrections Caught by the Fresh-Eyes 4-Expert Audit

Before implementing optimizations, four independent specialists verified every claim in our first draft directly against the source files and raw `.build/` traces. Catching these upfront prevents wasted work and blocks security regressions:

1. **`ShelfScrollTrigger.isRecordingScroll` is FALSE in production (`RuntimeConfiguration.swift:160–161, 212–217`):**
   Both `usesRealPasteboard` and `recordsPerfTimeline` are `false` when `mode != .uiTest`. The real causes of the Mac scroll numbers are:
   - **Benchmark observer effect (`PerfSignposts.swift:116–132`):** During `profile-scroll.sh`, `PerfTimeline.record` performs **synchronous main-thread `FileHandle.write()` on every 120 Hz scroll frame**, AND `scroll.swift:48` injects synthetic events at 90 Hz (beat-aliasing against 120 Hz ProMotion), inflating the `499–937` hitches! Also, `Setting.swift:24` defaults `shelfSurface` to `solid`, so the "Dark + Liquid Glass" run actually tested Dark Solid, not `.glassEffect`.
   - **Real production overhead (`ShelfScrollTrigger.swift:51–69`):** `.onScrollGeometryChange` still tracks unquantized `CGFloat` `rawContentOffsetX` at 120 Hz in production and acquires `ActivityGate.shared.noteActivity()`'s `Mutex` 120×/sec. Quantize `of:` to `Bool` (`offset > 200`) when `!isRecordingScroll` and drive `ActivityGate` from `onScrollPhaseChange`.
2. **Mac ~8% sync syscalls (`__open`, `stat`, `__getattrlist`, `getattrlistbulk`) in `benchCycleCollections`:**
   The trace culprit was `startUITestCommandPolling()` (`AppDelegate+UITest.swift:192–202`) polling `FileManager.contentsOfDirectory` at **50 Hz on `@MainActor`** during the 19 s benchmark! Meanwhile, the audit uncovered **two real production collection-switch hazards**:
   - **Smart collection `"Code"` (`PredicateRuleSet.swift:106–124`):** Faults every `.image`'s `ClipboardBlob` (`@Attribute(.externalStorage)`) on `mainContext` and scans >1,024 text clips via `displayPreviewText` (causing 100% FIFO cache thrashing in `PreviewTextCache`).
   - **`AppChipsRow.swift:49–52` (`installedAppName`):** Executes uncached synchronous `NSWorkspace.urlForApplication` + `FileManager.displayName(atPath:)` 5× per collection switch on `@MainActor`.
3. **Why iOS Light Mode (`31.59 ms/s`, `193 MB`) looked worse than Dark Mode (`23.78 ms/s`, `122.7 MB`):**
   `ClipCard.cardFill` in `PestoMobile` is **already 100% opaque in both Light and Dark** (`MobileAccent` → `AppTheme.cardHex`, alpha = 1.0); the translucent `Color.white.opacity(0.10)` fallback is dead code in `PestoMobile` and is only hit in `PestoKeyboard` (`QuickInsertCardFace.swift:69`). `test_02` looked worse only because it ran `RealisticSeed.install` inside the measured process (keeping `RealisticSeedArt`'s permanent static `Mutex` caches = **`+19 MB` handicap**) and had 1 outlier (`52.02 ms/s`; median `26.70 ms/s`, `n=5` vs `n=3`), while Dark Mode actually burned **`+4.1%` more CPU time**. The one genuine Light-only GPU penalty is `.shadow(...)` on custom `Path`s when `!isDark` in `FileSpecimenIcon.swift:147–152, 447–452, 533–537` (affects both Mac & iOS!).
4. **`rgba64_image_mark` (1.6%) + `rgba64_shade_axial_RGB` (0.4%) are NOT 16-bit thumbnails:**
   `kCGImageSourceThumbnailMaxPixelSize` doesn't control bit depth, and seed images are already 8-bit. Those symbols are **64-bit half-float (`RGBAh`) CPU CoreGraphics rasterization** caused by: `AnimatedImageView.swift:81` (`wantsUpdateLayer = false` + `NSView.draw(_:)`), `GlassCardModifier.swift:56–67` composite `.shadow` over `CardGlowView`'s `LinearGradient`, `SourceIconCache.swift:51` lazy `NSImage(data:)`, and `MicroDotAlphaGrid` (`ColorAndSnippetSpecimenViews.swift:72–79`) closure-backed `NSImage(size:flipped:drawingHandler:)`.
5. **Security-rejected & low-ROI proposals dropped from the plan:**
   - **REJECTED `K2.3` (30 s warm cache in `PestoKeyboard`):** Violates **ADR 0022** — iOS suspends extension timers immediately when a keyboard dismisses, turning a "30 s" timer into hours of unpurged decrypted clips in RAM and missed History Lock / Clear / Disable Darwin notifications. Keep `viewDidDisappear` 100% zero-retention.
   - **REJECTED unguarded debouncing of destructive `QuickInsert` / `Widget` updates:** Delete, Treat as Secret, Mark as Sensitive, Cover App, Lock Collection, Timed Expiry, Hide Clip Contents, and Disable MUST strip immediately (`narrowQuickInsert` + new `narrowWidget(removing:)`); debounce **only** the subsequent full backfill, and flush on `.background`.
   - **DROPPED `K1.2` (UIKit frame-0 shell) & `K1.3` (removing `.quiet` blanking):** `viewDidLoad` is only `12.2 ms` (the 480 ms is `dyld` linking `PestoCoreFramework`!), and `.quiet` (`KeyboardRootView.swift:148–157`) only hides the skeleton placeholder while loading, never delaying ready clips.
   - **DEFERRED `M5` (lazy Drag Lift rewrite) & DROPPED `E2` (`RecentClipsProvider` CoW claim):** Drag lift is already `1.69 ms` on a 7.1 MB PNG (10× inside a 16 ms frame) and lazy cross-actor drag introduces Lock/secret/SwiftData lifetime risk; Swift's `WidgetSnapshot` value type already shares `Data` buffers via CoW across timeline entries.

---

## 3. Complete Measured Baselines (2026-12-29, `Profile -O`)

### 3A. Physical iPhone 16 Pro (`iOS 27.3`, 120 Hz ProMotion, 1,200 `RealisticSeed` Clips)

| Test | Scenario | Key Latency / Smoothness Metrics | CPU / Memory | Thermal / Notes |
|---|---|---|---|---|
| `test_00` | Blank Empty Cold Launch | **`0.648 s`** (`0.61–0.71 s`) | Baseline | Nominal / Pass |
| `test_15` | Preloaded 1,200-Clip Cold Launch | **`0.944 s`** (`0.88–1.05 s`) — **`+296 ms` (+46%)** over blank | Seeded | Nominal / Pass |
| `test_01` | Fast Ballistic Scroll (6 flicks, Light) | **`83.3 fps`**, **`12.59 ms/s`** decel (peak `21.1 ms/s` / `50 ms`) | `5.79 s` CPU; **`177.2 MB`** peak / `141.1 MB` steady | Nominal / Pass |
| `test_02` | Aggressive Interrupted Flicks (16× `5,500 pt/s`, Light, `n=5`) | **`89.2 fps`** decel / **`64.9 fps`** drag; **`31.59 ms/s`** avg decel (**median `26.70`**, peak `52.02`), **`47.23 ms/s`** drag | `27.66 s` CPU; **`193.0 MB`** peak / `141.4 MB` steady *(includes `+19 MB` in-process seed cache)* | Nominal / Pass |
| `test_19` | Aggressive Interrupted Flicks (16× `5,500 pt/s`, Dark, `n=3`) | **`90.1 fps`** decel / **`69.9 fps`** drag; **`23.78 ms/s`** decel (peak `34.53`), **`39.01 ms/s`** drag | **`28.78 s` CPU (`+4.1%`)**; **`174.0 MB`** peak / `122.7 MB` steady | Fair→Serious / Pass |
| `test_03` | Continuous Slow Thumb Drag (`650 pt/s`) | **`108.0 fps`**, **`10.09 ms/s`** drag (peak `50.4 ms/s` / `33.3 ms`) | `4.73 s` CPU; `141.5 MB` peak / `106.0 MB` steady | Nominal / Pass |
| `test_18` | Deep Marathon Scroll (24↓ + 24↑ flicks across hundreds of cards) | **`21.36 ms/s`** decel (peak `29.4 ms/s` / `91.7 ms`), **`47.51 ms/s`** drag (peak `95.0 ms/s`); collapsed to **`20.1 / 7.2 fps`** | `91.0 s` CPU; **`199.3 MB`** peak / `140.7 MB` steady (`-0.98 MB` net — no leak) | Nominal→Serious / Pass |
| `test_04` | Tap-to-Copy Burst (4 cards) | `2.61 s` XCUITest wall | `0.95 s` CPU; `125.0 MB` peak | Nominal / Pass |
| `test_05` | Collection Switch (`All→Pinned→Trip→All`) | `3.95 s` XCUITest wall | `1.25 s` CPU; `159.5 MB` peak | Nominal / Pass |
| `test_06` | Live Search + Scroll (`"pesto"` → `"basil"`) | `13.99 s` XCUITest wall | **`4.45 s` CPU**; `163.1 MB` peak | Nominal / Pass |
| `test_07` | Ask Pesto (`"code from last week"`) | `7.64 s` wall (`9.07 s` cold → `6.90 s` warm) | `2.36 s` CPU; `150.7 MB` peak | Nominal / Pass |
| `test_08` | Multi-Select (pick 4 → Done) | `4.58 s` XCUITest wall | `1.37 s` CPU; `130.2 MB` peak | Nominal / Pass |
| `test_09` | Long-Press → Clip Details (card 0) | `7.66 s` XCUITest wall | `1.83 s` CPU; `155.9 MB` peak / `115.5 MB` steady | Nominal / Pass |
| `test_20` | Long-Press Heavy 20 KB JSON Card | `5.35 s` XCUITest wall | **`2.08 s` CPU**; `114.5 MB` peak | Serious / Pass |
| `test_10` | Edit Clip Text & Save | `11.70 s` XCUITest wall | **`3.36 s` CPU**; `123.7 MB` peak | Nominal / Pass |
| `test_11` | On-Device AI Action (`Summarize`) | Skipped in `-UITestMode` (AI menu disabled/unavailable) | — | Skipped cleanly |
| `test_12` | Delete + Undo (Sealed Undo Restore) | `5.84 s` XCUITest wall | `2.26 s` CPU; **`205.6 MB` peak / `199.2 MB` steady** (highest RAM!) | Nominal / Pass |
| `test_13` | Snippet Fill-In Sheet (`Dinner Invite #7`) | `5.30 s` XCUITest wall | `1.45 s` CPU; `110.1 MB` peak | Nominal / Pass |
| `test_14` | Warm Foreground Resume (Home → Activate) | `2.27 s` wall | **`2.04 s` CPU**; **`+6.2 MB/resume`** (`140.8→146.0→155.2 MB`) | Nominal / Pass |
| `test_16` | Orientation Rotation (Portrait ↔ Landscape) | `2.83 s` wall | `0.66 s` CPU; `162.4 MB` peak | Nominal / Pass |

### 3B. Real Live `PestoKeyboard.appex` (`test_21`) & Isolated Stage Breakdown (`test_17`) on iPhone 16 Pro

Fixture: **`782 KB`** encrypted `QuickInsertFile`, **`680` clips**, **`120` sealed thumbnails**, **`8` animated GIFs**, isolated sibling sandbox `bench-quick-insert/` + real Keychain XPC (`quickInsertBenchKey`).

| Run | Process Age | `viewDidLoad` | `keyFetch` (Keychain XPC) | `fileOpen` (AES-GCM + JSON) | `additions` | `menuBuild` | `predecode6` | `totalOpen` | `firstRender` (CA commit) | `phys_footprint` | Jetsam Avail |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| **Live Open #1 (Cold `.appex`)** | **`534 ms`** | `12.2 ms` | `1.1 ms` | `6.3 ms` | `0.5 ms` | `3.4 ms` | `0.0 ms` | `11.3 ms` | **`53.5 ms`** | `19.7 MB` | `157.3 MB` |
| **Live Open #2 (Warm proc, new VC, `thermal=serious`)** | `12.4 s` | `2.0 ms` | **`7.1 ms`** | **`14.6 ms`** | `0.6 ms` | `4.2 ms` | `0.0 ms` | **`26.6 ms`** | `31.2 ms` | `23.0 MB` (`+3.3`) | `154.0 MB` |
| **Live Open #3 (Warm proc, new VC, `thermal=serious`)** | `24.8 s` | `1.8 ms` | **`7.0 ms`** | **`14.7 ms`** | `0.9 ms` | `4.3 ms` | `0.0 ms` | **`26.8 ms`** | `27.6 ms` | `24.1 MB` (`+4.4`) | `152.9 MB` |
| **Isolated Stage Bench (`test_17`, top-6 thumbs present)** | — | — | in-mem | `5.2 ms` | `0.2 ms` | `1.0 ms` | **`10.4 ms`** | `16.8 ms` | — | `+10.0 MB` delta | — |

*Isolated `test_17` post-open ops:* `specimen60 = 1.7 ms`, `search_cold = 3.0 ms`, `search_warm = 0.22 ms`, `gif_open+frame = 0.7 ms`. *(Note: `recordBenchOpenIfNeeded` runs at the end of `commitOpened` after `open()` completes, so `firstRender` measures end-to-end `viewWillAppear` → `open()` → `commitOpened` → CoreAnimation commit, while `totalOpen` measures the background `open()` work alone.)*

### 3C. macOS Extensive Baseline (`Profile -O`, Apple Silicon, `RealisticSeed` 1,200 Clips + 5,000-Clip Search)

| Category | Benchmark | Measured Result | Budget / Target | Status |
|---|---|---|---|---|
| **Trackpad Scroll** | Light Standard (6 sweeps, 5,742 pt) | **499 hitches / 5,896 ms**, worst **125 ms**; frame median `16.1 ms`, **p95 `43.6 ms`**, **max `143.7 ms`** *(partially inflated by sync `PerfTimeline` write + 90 Hz scroll pacing)* | p95 `< 33 ms` (ideal `< 16.7 ms`), max `< 100 ms` | **Over budget** |
| **Trackpad Scroll** | Dark Solid + LinkStub (6 sweeps, 5,742 pt; `SHELF_SURFACE` defaulted to `solid`) | **509 hitches / 5,867 ms**, worst **108 ms**; p95 **`42.4 ms`**, max **`126.6 ms`** *(re-measure with `SHELF_SURFACE=glass`!)* | p95 `< 33 ms`, max `< 100 ms` | **Over budget** |
| **Trackpad Scroll** | Deep Marathon (24 sweeps, 109,020 pt) | **937 hitches / 20,041 ms**, worst **208 ms**; p95 **`55.5 ms`**, max **`238.0 ms`** | p95 `< 33 ms`, max `< 100 ms` | **Over budget** |
| **Keyboard Arrows** | Light `benchArrowSteps` (40 steps) | `focusMove` p50 `25.26 ms`, **p95 `33.19 ms`**, max `46.35 ms`; `3.2` cards/step | p95 `< 35 ms` (ideal `< 16.7 ms`) | Near cap |
| **Keyboard Arrows** | Light / Dark `benchArrowHold` (60 held) | Light p95 `30.73 ms`, **max `75.98 ms`**; Dark p95 `23.25 ms`, **max `83.96 ms`** | p95 `< 35 ms` | Spike at 76–84 ms |
| **Collection Switch** | Light / Dark `benchCycleCollections` | Light p50 `68.83 ms`, **p95 `94.49 ms`**, **max `104.84 ms`**; Dark p95 **`94.07 ms`** (`10.1` cards/switch) | p95 `< 100 ms` (ideal `< 35 ms`) | Near cap |
| **Collection Hold** | Light / Dark `benchCycleHold` | Light `collectionKey` p95 `16.07 ms`, switch `28.65 ms`; Dark `18.65 / 28.75 ms` | p95 `< 50 ms` | Healthy |
| **Time Profiler** | `benchCycleCollections` Top Main-Thread Frames | **`53.2% AG::Subgraph::update`**, `2.0% swift_release`, `1.9% MetadataCacheKey::==`, `1.6% rgba64_image_mark`, `0.4% rgba64_shade_axial_RGB`, plus `~8%` sync syscalls *(harness 50 Hz `UITestCommandQueue` + prod `AppChipsRow` / `PredicateRuleSet`)* | 0% sync I/O, `< 25%` AG | **Actionable hotspots** |
| **First Open** | Cold (before prewarm) vs Pre-warmed | Cold **`276.8 ms`** (`272.4–294.4 ms`); Warm **`66.0 ms`** (`63.2–72.0 ms`) | `< 100 ms` | **Cold 2.8× over** |
| **Memory** | Post-walk Steady-State + XPC Helpers (`realistic`) | Main **`151 MB`** (peak **`156 MB`**) + `PestoImageDecoder.xpc` **`32.0 MB`** = **`183.0 MB`** total | `< 150 MB` | **Over budget** |
| **Idle Power** | 30 s Idle w/ `SyncFolderWatcher` | `0.033%` CPU, `0.00/s` pkg idle wakeups, `2.07/s` interrupt wakeups, `0.0 KB` writes | `< 0.5%` CPU | Healthy |
| **Right-Click Menu** | `buildNativeContextMenu` (`json_512KB`) | **Cold `74.18 ms`** / **Warm `21.81 ms` p50** (`22.03 ms` max) | `< 16 ms` (ideal `< 8 ms`) | **4.6× over frame** |
| **Right-Click Menu** | `buildNativeContextMenu` (`html_512KB`) | **Cold `18.47 ms`** / Warm `1.95 ms` *(re-measure with encoded `RichTextPayload` after `#541` fix)* | `< 16 ms` | **Over frame cold** |
| **Right-Click Menu** | `buildNativeContextMenu` (other 5 archetypes) | `png_7.1MB` `5.24/1.20 ms`, `url_entities_og` `2.68/0.91 ms`, `files` `0.99/0.77 ms`, `jwt` `0.81/0.77 ms`, `multi_25` `4.40/1.14 ms` | `< 16 ms` | Fast in-memory |
| **Right-Click Open** | `menuWillOpen` (`png_7.1MB` barcode decrypt) | **`5.53 ms`** `@MainActor` *(had 5 ms `RunLoop` floor in initial run; real multi-MB Retina PNGs still block `@MainActor`)* | `0 ms` on `@MainActor` | **Hover freeze risk** |
| **Quick Look Scrub** | `prepareFile` (10 mixed encrypted clips) | Total `26.05 ms`, p50 `1.23 ms`, p95 `5.13 ms`, max `5.71 ms` | `< 50 ms` | Watch 25 MB files |
| **Drag-and-Drop Lift** | `makeItemProvider` (`png_7.1MB` / `text_200KB`) | PNG `1.69 ms` (max `4.88 ms`); Text `0.40 ms` | `< 16 ms` | Healthy (defer rewrite) |
| **Live Search 5,000** | `HistoryIndex` build + typing + backspace | Index build `105.3 ms`; Typing **`0.25 ms`** p50 / `0.35 ms` max; Backspace **`0.25 ms`** | `< 4 ms` | Core blazing fast |
| **History Lock→Unlock** | Cold rebuild (`RealisticSeed` 1,200 clips) | **`72.6 ms`** | `< 50 ms` | Moderate stall |
| **Write Storm** | QuickInsert + Widget + Extension Decodes | QuickInsert build **`505.5 ms`** (`771 KB`, `+2.5 MB`), AutoFill read `4.32 ms`; Widget build **`88.9 ms`** (`144 KB`), decode `0.45 ms`; **`972 KB`** logical writes | `< 60 ms` / minimal writes | **Heavy CPU & I/O** |

---

## 4. Master Quick-Reference Matrix — How to Improve Every Single Measured Metric

| Metric | Baseline | Exact Root Cause | Concrete Fix | Target | Security Guardrail |
|---|---|---|---|---|---|
| **Core Crash (`SIGTRAP`)** | Deterministic under delete vs read | Unserialized `ModelContext` readers faulting deleted `\.blob` | Two-Phase synchronous `StorageService` DTO read (ephemeral `ModelContext` + prefetch `\.blob` + eager `Data` copy) → off-actor crypto/disk | **0 crashes** | Generation guard on commit; zero `@MainActor` wait from `StorageService` |
| **Mac Trackpad Scroll** | 499–937 hitches, p95 43.6–55.5 ms | Harness sync `FileHandle.write()` + 90 Hz beat; prod `ViewThatFits`, `.shadow` order, live `.blur(14)`, 60 Hz `NSView.draw` GIFs, 70-deep `ClipboardCard`, 120 Hz `onScrollGeometryChange` | Buffer `PerfTimeline` + native scroll pacing; quantize `onScrollGeometryChange` to `Bool`; replace `ViewThatFits`; fix `.shadow` path; pre-render 10 px backdrop; layer-back & pause GIFs; hoist `@AppStorage`/`.popover`/`.onDrop` | **< 25 hitches**, p95 **`< 16.7 ms`** | Pre-rendered backdrops memory-only in `ThumbnailCache` (never secrets/NSFW/covered; XPC-sanitized per ADR 0019) |
| **Mac Arrows (`focusMove`)** | p95 30–33 ms, max 76–84 ms | `focusedID` invalidates `GridView` + 3.2 cards + animated `MeshGradient` wash | Equatable per-card focus token (rebuild 2 cards only) + throttle `MeshGradient` during `benchArrowHold` | p95 **`< 16.7 ms`**, max **`< 30 ms`** | Preserve VoiceOver focus announcements |
| **Mac Collection Switch** | p95 94 ms, max 105 ms (`53.2% AG`) | Triple `GridView.body` rebuild (`collectionShift`/`Opacity`), double `.id`, `AnyTransition`, `PredicateRuleSet` `"Code"` blob-fault + FIFO thrash, `AppChipsRow` `NSWorkspace` syscalls | Move shift/opacity animation to container wrapper; drop double `.id` + `AnyTransition`; store `contentShape` bits in `HistoryRow`; memoize `installedAppName` | p95 **`< 35 ms`** | `HistoryRow` holds only non-sensitive shape bitmask (no plaintext) |
| **Mac Cold First Open** | `276.8 ms` (warm `66.0 ms`) | Late `ShelfPrewarm` (5 s) + full 1,200-clip index warm-up before paint | Fix `ShelfPrewarm` privacy gaps first, trigger at ~1.5 s post-launch, split top-200 immediate + async tail index | **`< 95 ms`** | **Fix `ShelfPrewarm.swift:46–66`** to check `LockedCollections`, `isContentCovered`, `!isNSFW`, `!isAlwaysCovered` before moving earlier |
| **Mac Steady Memory + XPC** | `151 MB` + `32 MB` XPC = `183 MB` | `ThumbnailCache.swift:45` point-size undercount (up to 8× on Retina wide-gamut) + `PestoImageDecoder.xpc` missing `autoreleasepool` / idle disconnect / `MallocLargeCache=0` | Fix `ThumbnailCache` to `cgImage.bytesPerRow * cgImage.height`; evict thumbnails on shelf close/idle; add `autoreleasepool`, `MallocLargeCache=0`, and ref-counted 30 s idle XPC disconnect | **`< 115 MB`** main / **`< 140 MB`** total | Fail-closed Strict XPC policy preserved (ADR 0019) |
| **Mac Idle Power** | `0.033%` CPU, `0.00/s` pkg wakeups | Already healthy | Maintain; ensure idle timers (XPC disconnect, thumbnail trim) use one-shot timers that cancel when idle | `< 0.5%` CPU | Zero background network |
| **Mac Right-Click Menu** | `json_512KB` `74.2 / 21.8 ms`; `menuWillOpen` `5.53 ms+` | Double sync `StructuredPaste.offered`; `@MainActor` `loadImageData` in `menuWillOpen`; sync `NSDataDetector`/`AIAvailability`/`fileExists` | Lazy `NSMenuDelegate.menuNeedsUpdate` for `Paste As`/`Copy As` (or single-pass + keyed LRU); off-main barcode fetch via `(itemID, container)` + generation token; cache `AIAvailability` + async `fileExists` | **`< 8 ms`** cold/warm, **`0 ms`** hover | Check `isHistoryLockedNow()` & `!concealment.isConcealed` FIRST; never cache secrets/covered/NSFW; purge caches in `StorageCachePurge`; keep XPC decode (ADR 0019) |
| **Mac Quick Look Scrub** | `26.05 ms` / 10 clips | Sync `blob.decryptedData()` + `PrivateFile.write` on `@MainActor` | Cancellable off-main task with generation counter canceling skipped clips mid-scrub | **`< 15 ms`** even on 25 MB files | Re-check Lock & `!isContentCovered` before presenting; clean temp files on close/Lock |
| **Mac Drag Lift** | `1.69 ms` (`7.1 MB` PNG) | Already 10× inside 16 ms budget | **Defer** lazy rewrite; monitor 25 MB regression | `< 16 ms` | Avoids Lock/secret/SwiftData cross-actor drop complexity |
| **Mac 5,000-Clip Search** | `0.25 ms` p50 (`index_build 105.3 ms`) | Already 16× faster than 4 ms budget | Keep fast path; add `contentShape` bits to `HistoryRow` for smart collections | `< 1 ms` | Sealed search vectors (ADR 0002) untouched |
| **Mac Lock → Unlock** | `72.6 ms` | Synchronous 1,200-clip rebuild before first paint | Materialize top-100 visible clips first (`< 15 ms` paint), build tail search arena asynchronously | **`< 35 ms`** | Never reveal before biometric/password unlock completes |
| **iOS Cold Launch** | `0.648 s` blank → `0.944 s` (+296 ms) | Full 1,200-clip fetch + `HistoryIndex` + `pruneHistory` before first frame | Fetch newest **60 unexpired clips** first (`fetchLimit = 60`), hydrate tail + `pruneHistory` post-frame | **`< 0.72 s`** | Gate on `!isHistoryLockedNow()` and exclude `timedExpiry <= .now` so expired credentials never flash |
| **iOS 120 Hz Scroll (Light/Dark/Slow/Deep)** | `10.1–31.6 ms/s` decel, `47.5 ms/s` drag, `174–199 MB` peak | `.scrollPosition(id: $position)` full-grid rebuild; `CardFootLineView` `ViewThatFits`; `ThumbnailCache` **9× `@3x` undercount**; iOS **PNG encode→decode** double-work; `.onScrollVisibilityChange` on 100% of cards; live `.blur(14)`; `ItemFootLineView` `SHA256`; `AnimatedPicture` `@MainActor` decode; `FileSpecimenIcon` Light-only `.shadow` | Remove `$position` binding; fix `ThumbnailCache` byte cost; return `CGImage`/`UIImage` directly on iOS + `preparingForDisplay()`; replace `ViewThatFits`; gate `.onScrollVisibilityChange` to animated cards; pre-render 10 px backdrop; O(1) icon lookup; off-main `AnimatedPicture` decode; drop Light-only custom-path `.shadow` | **`< 5 ms/s`** decel & drag, **`115+ fps`**, **`< 140 MB`** | Pre-rendered backdrops memory-only in `ThumbnailCache`; never secrets/NSFW/covered |
| **iOS Tap-to-Copy / Search / Edit / Long-Press / Collection / Ask / Rotation** | Search `4.45 s` CPU, Edit `3.36 s`, JSON Long-Press `2.08 s` | Grid-wide `flashedClipID` invalidation; un-debounced search; Edit rebuilding store/sidecars before dismiss; sync `CardMenu` `StructuredPaste`/`EntityDetector`; `LibraryGrid` re-render storm | Per-card flash overlay; 60 ms search debounce; defer Edit re-encrypt/sidecar until post-dismiss; lazy/cached `CardMenu` (same guardrails as M2); stable `ClipCard` IDs across rotation | **-50–70% CPU** | Same `CardMenu` secret/Lock guardrails as M2 |
| **iOS Delete + Undo RAM** | **`205.6 MB`** peak / `199.2 MB` steady | `deleteItems`/`restore` nuking `StorageCachePurge.clearPlaintextMemos()` for 1 clip + immediate 4-context `QuickInsert`/`Widget` rebuild + `ThumbnailCache` 9× undercount | Evict only deleted IDs from preview memos; keep immediate `narrowQuickInsert`/`narrowWidget` strip + debounce ONLY full backfill (2 s); fix `ThumbnailCache` byte cost; ephemeral `ModelContext`s | **`< 150 MB`** peak | Immediate strip on Delete/Secret/Cover/Lock/Expiry; full wipe on History Lock / Clear History untouched |
| **iOS Warm Resume** | **`+6.2 MB/resume`**, `2.04 s` CPU | `.inactive`/`.background`/`.active` triple-firing `QuickInsert` writes + dropping & reloading entire `SimilarityIndex` on long-lived `StorageService.modelContext` (no `rollback()`) | Coalesce lifecycle hooks + dirty-flag `Activation`; keep `SimilarityIndex` warm unless memory-warned or locked; `rollback()`/ephemeral contexts | **`0 MB`** drift, **`< 0.4 s`** CPU | Still purge `SimilarityIndex` & caches immediately on History Lock / Clear History |
| **Live `PestoKeyboard.appex` Cold Spawn** | **`534 ms`** (`~480 ms` pre-render) | Monolithic `PestoCoreFramework` + `InboxItemReader.swift` pulls `SwiftData`/`Vision`/`AVFoundation`/`CoreSpotlight` into `dyld` | Split lightweight **`PestoExtensionCore.framework`** + move video/PDF helpers out of keyboard's `InboxItemReader` target | **`< 220 ms`** | Zero relaxation of `ExtensionBoundaryTests` / `ExtensionBinaryNetworkTests` |
| **Live `PestoKeyboard.appex` Warm Open** | `26.6–26.8 ms` open (`+10.4 ms` `predecode6`) | `predecode6` blocks `commitOpened`; `SealedFileEnvelope.open` double-copies; 3× Darwin notification storm | Commit `model.menu` before parallel `predecode6`; zero-copy `SealedFileEnvelope.open`; 1× coalesced Darwin notification | **`< 12 ms`** | **Keep `viewDidDisappear` 100% zero-retention (ADR 0022 — NO 30 s warm cache!)** |
| **Live `PestoKeyboard.appex` RAM Growth** | `19.7 → 23.0 → 24.1 MB` (`+4.4 MB` / 3 opens) | `UIHostingController` not detached in `viewDidDisappear` (retains `@State loadedGIF`), uncancelled detached GIF tasks, `isolated deinit` async delay, `passUnretained` Darwin observer UAF risk | Detach `host` in `viewDidDisappear`; cancel detached GIF task; weak-box `CFNotificationCenter` observer; `StreamingGIFView` `.default` mode + off-main decode; `CardFootLineView` no `ViewThatFits`; drop `.clear` shadow + opaque dark `QuickInsertCardFace`; verify `liveVCCount` over 10 opens | **Flat plateau (`0 MB` leak)** | Hardens against UAF & Jetsam kills without retaining clips |
| **Cross-Surface Write Storm** | QuickInsert `505.5 ms` + Widget `88.9 ms` (`972 KB` writes) | `SensitiveContentDetector.detectAnywhere` runs ~500,000 single-threaded ICU regex calls/rebuild + image OCR bypasses `cleanTextCache` + separate decrypts | Single-pass multiline regex + UTF-8 prefilter in `detectAnywhere`; cache image OCR in `QuickInsertCleanTextCache`; parallelize across cores; share DTO read pass; immediate strip + debounced backfill | QuickInsert **`< 60 ms`** cold / **`< 10 ms`** warm | Hash-skip includes lock/expiry/theme/surface/catalog state; flush pending strip/backfill on `.background` |
| **`PestoAutoFill` & `PestoShare`** | Sync `Self.loadSet()` on main; 2 s `DispatchSemaphore` | Blocking main thread on Keychain XPC + 3 MB decrypt (`AutoFill`); semaphore video poster + full bitmap decode (`Share`) | Async `AutoFillViewController` load with immediate shell; async `AVAssetImageGenerator.image(at:)` + `CGImageSourceCreateThumbnailAtIndex` in `PestoShare` | **`0 ms`** main block | Zero change to HPKE inbox or Keychain isolation (ADRs 0021, 0022) |

---

## 5. Detailed Metric-by-Metric Optimization Playbook

### P0 — Production Stability (Fix First, Before Any Perf Refactors)

#### P0.1 — Deadlock-Free Two-Phase SwiftData Serialization (Delete vs Snapshot/Sidecar Readers)
- **Root Cause:** `QuickInsertSelection.set` (`Sources/Core/Paste/QuickInsertSelection.swift:171–218`), `QuickInsertThumbStore`, `QuickInsertGIFStore`, `QuickInsertPictureStore`, `WidgetSnapshotKeeper`, `ThumbnailService.loadThumbnail`, `ClipContent.load`, `StorageWork.rankSemantic`, `InsightsSummary`, and `@MainActor` `mainContext` `item.blob` accesses fault `\ClipboardItem.blob` (`@Attribute(.externalStorage)`) on unserialized `ModelContext`s while `StorageService` runs `deleteItems`, `clearNonPinned`, `pruneHistory`, or `pruneTimedExpirations`, triggering `SwiftData._assertionFailure` (`SIGTRAP`).
- **Critical Architecture Rule (Do NOT deadlock or stall pasteboard capture):**
  - **NEVER** `await` a `@MainActor` task from inside `StorageService`'s `@ModelActor` (guaranteed deadlock when `@MainActor` awaits `StorageService`).
  - **NEVER** run the `505 ms` crypto/regex/imaging/disk write inside `StorageService`'s serial `@ModelActor` (stalls live clipboard capture!).
- **How to Fix (Two-Phase DTO Split):**
  1. **Phase A (Synchronous on `StorageService`, 0 `await`s inside):** Add synchronous `StorageService` projection methods (strict mutual exclusion with every delete/prune/clear commit!). Open a short-lived **ephemeral `ModelContext(modelContainer)`** (prevents long-lived `StorageService.modelContext` from bloating across 1,200 faults), set `descriptor.relationshipKeyPathsForPrefetching = [\.blob]`, eagerly copy `_PFExternalReferenceData` into contiguous `Data(bytes:count:)` inside `autoreleasepool`, and return pure `Sendable` DTO structs.
  2. **Phase B (Off-actor `@concurrent`):** Run AES-GCM decryption, `SensitiveContentDetector`, thumbnail/GIF generation, JSON encoding, and atomic disk writes exclusively on the immutable `Sendable` DTOs. Stamp a monotonic `historyGeneration` counter before Phase A and drop the write if a destructive commit incremented the generation before disk commit.
  3. **Test:** Deterministic stress test deleting 50 items mid-`QuickInsertSelection.set` + `WidgetSnapshotSelection.snapshot` + `ThumbnailService.loadThumbnail` loop → verify **0 crashes** and **0 stale rows written**.

---

### P1 — Cross-Platform Memory & Image Pipeline Wins (Affects Both Mac & iOS!)

#### X1 — Fix `ThumbnailCache.swift:45` 9× `@3x` Memory Undercount (Biggest Single RAM Win!)
- **Root Cause:** `Sources/Core/Storage/ThumbnailCache.swift:45` estimates entry cost as `Int(entry.image.size.width * entry.image.size.height * 4)`. On iOS (`@3x`), `UIImage.size` is in **points** (9× smaller than pixels!), and on macOS (`@2x` Display-P3 / wide-gamut), `NSImage.size` is in points (4×–8× smaller than actual backing bytes!). A nominal `32 MB` cache silently holds **`100–288 MB`** of live decoded bitmaps!
- **How to Fix:**
  - Compute true backing byte cost from the underlying `CGImage`: `cgImage.bytesPerRow * cgImage.height` (falling back to `width * scale * height * scale * 4` only if `cgImage` is nil).
  - Audit sibling caches (`CardMedia.animationCache` 48 MB, `CardMedia.linkStillCache` 24 MB) to ensure they also count true decoded backing bytes and tighten iOS limits appropriately for 4–8 GB devices.

#### X2 — Eliminate iOS In-Process PNG Encode→Decode Double-Work (`ClipThumbnail.swift:158` + `MediaDecodeBackend.swift:81`)
- **Root Cause:** On macOS, `PestoImageDecoder.xpc` (ADR 0019) serializes downsampled thumbnails as PNG across the XPC boundary. On iOS (where decoding runs in-process without XPC), `ImageDownsampler.thumbnailPNG` encodes a fresh `CGImage` to PNG bytes only for `CardMedia.decode` to immediately decode those PNG bytes back into a `UIImage`! That wastes **40–60% of thumbnail CPU** and doubles transient heap allocations during scrolling.
- **How to Fix:**
  - On `#if os(iOS)` (in-process), return the downsampled `CGImage` / `UIImage` directly from `MediaDecodeBackend`, call `preparingForDisplay()` off-main before inserting into `ThumbnailCache` so UIKit never stalls `@MainActor` doing late texture upload/decompression, and skip the redundant PNG encode→decode roundtrip entirely.
  - Apply `preparingForDisplay()` off-main to `ItemFootLineView` catalog icons, `GIFFrames.swift:54`, `StreamingGIFView.swift:149`, and `MobileMicroDotGrid`.
  - Keep the XPC PNG boundary untouched on macOS (ADR 0019).

#### X3 — Replace `ViewThatFits` on BOTH macOS AND iOS/Keyboard Cards
- **Root Cause:** `ViewThatFits` measures 5–8 candidate subtrees per card during scroll layout on macOS (`Sources/Features/Grid/ClipboardCard+MetaLine.swift:76–88`) **AND** on every iOS, iPadOS, AutoFill, and Keyboard card (`Sources/MobileShared/CardFootLineView.swift:58–61`)!
- **How to Fix:** Replace both with a single deterministic `HStack` using `.layoutPriority(...)`, `.fixedSize(horizontal: true, vertical: false)` on compact pills, and `.truncationMode(.tail)` on app/collection labels. Cuts per-card AttributeGraph & layout cost by 4–6× across all platforms.

#### X4 — Fix Light-Only Custom-Path Shadows in `FileSpecimenIcon.swift` (Mac & iOS)
- **Root Cause:** `Sources/Shared/Components/FileSpecimenIcon.swift:147–152, 447–452, 533–537` applies `.shadow(color: .black.opacity(0.06–0.08), radius: 1.5, y: 1)` ONLY when `!isDark` on non-rect custom `Path`s (`DogEaredPageShape`, `folderBackPath`) filled with `LinearGradient`, forcing offscreen CoreAnimation shadow rasterization on every `.file` card (`8.3%` of `RealisticSeed`) in Light Mode.
- **How to Fix:** Replace the custom-path `.shadow` with a crisp hairline stroke/offset fill (or pre-rasterized flat sheet edge) matching the calm Pesto stationery look with zero offscreen render pass.

---

### macOS Optimizations — How to Improve Every Measured Mac Metric

#### M1 — Mac Trackpad Scroll & AttributeGraph (`53.2% AG::Subgraph::update` → `< 25` hitches, `p95 < 16.7 ms`)
1. **Quantize `ShelfScrollTrigger.onScrollGeometryChange` (`Sources/Features/Grid/ShelfScrollTrigger.swift:51–69`):**
   - When `!isRecordingScroll` (100% of production users), transform `of:` to return a quantized `Bool` (`offset > 200` for edge affordance) instead of raw `CGFloat` `rawContentOffsetX`, and drive `ActivityGate.shared.noteActivity()` from `.onScrollPhaseChange` instead of acquiring `Mutex` 120×/sec.
   - Fix the benchmark observer effect in `PerfSignposts.swift:116–132` (buffer `PerfTimeline.record` in memory and flush on idle/exit instead of synchronous main-thread `FileHandle.write()` per frame!) and pace `scroll.swift:48` natively.
2. **Slim `ClipboardCard.Body` & `GridView` (`53.2% AG::Subgraph::update`, `1.9% MetadataCacheKey::==`):**
   - Hoist the `6` `@AppStorage` KVO observers per card (`60` `UserDefaults` observers per collection switch!) and `3` `.popover`s (`ClipboardCard.swift:57–58, 96–97, 274–315`) up to `GridView` / a single shared `CardDisplaySettings` value passed in.
   - Move `collectionShift` and `collectionOpacity` animation state out of `GridView.body` onto a lightweight container wrapper so collection switches stop rebuilding `GridView.body` (and re-allocating 50+ `cardActions` + 35+ `KeyboardNavigationWrapper` closures) **3× per switch**.
   - Remove the redundant double `.id(...)` (`GridView+Card.swift:331–332`), replace `AnyTransition` existential (`GridView+Actions.swift:103`) with a concrete transition, remove the `.hoverCard` `AnyView` wrapper, and avoid passing a `@ViewBuilder` closure into `ShelfScrollContainer` that re-evaluates `content()` unnecessarily.
   - Remove unconditional `.onDrop` delegate from every realized card (attach only when dragging or at the shelf level) and stop observing `@Observable isScrolling` inside every `ClipboardCard.swift:371` (hold one shelf-level hover timer in `GridView` instead of invalidating every card on scroll start/stop).
   - Read `item.metadata` once per card render; gate `CardAccessibility` `spokenMask` regex on `NSWorkspace.shared.isVoiceOverEnabled`; move `registerMenuProvider()` out of `body`.
3. **Fix `.shadow` ordering & Liquid Glass translucent shadow (`Sources/Features/Grid/GlassCardModifier.swift:56–67`, `FileCardBody.swift:138`):**
   - **Do NOT add `.compositingGroup()`** (forces an offscreen pass!).
   - Move `.shadow` onto the base rounded-rect fill *before* `markTint` and `CardGlowView` overlays for Solid mode (`rgba64_shade_axial_RGB` disappears).
   - For **Liquid Glass mode** (where `AdaptiveCardFill` in `AdaptiveMaterial.swift:135` is translucent `0.10`/`0.58`), attach an explicit analytical `CALayer.shadowPath` (or shadow-only opaque under-layer clipped outside the card bounds) so CoreAnimation never rasterizes the translucent card alpha offscreen. Re-verify with `SHELF_SURFACE=glass`!
4. **Pre-render `.fit` picture backdrops (`Sources/Features/Grid/ClipboardCard+ContentFirst.swift:250–261`):**
   - Generate a 10 px bitmap backdrop once off-main inside `ThumbnailService` (mirroring `KeyboardThumbnails.backdrop(of:)`), stored **memory-only** inside `ThumbnailCache.Entry` (so it automatically inherits generation & History Lock purges), derived strictly from XPC-sanitized PNGs (ADR 0019), and **never** generated for secrets, NSFW, `alwaysCovered`, pending, or covered clips.
5. **Eliminate `rgba64_image_mark` (1.6%) CPU software rasterization:**
   - Convert `AnimatedImageView.swift:81` from `wantsUpdateLayer = false` + `NSView.draw(_:)` + 60 Hz `RunLoop.main` `Timer` to layer-backed `CALayer.contents` swaps at the GIF's native frame interval (8–15 Hz), paused while `isScrolling == true`.
   - Decode `SourceIconCache.swift:51` into `NSImage(cgImage:size:)` off-main instead of lazy `NSImage(data:)`.
   - Replace `MicroDotAlphaGrid` (`ColorAndSnippetSpecimenViews.swift:72–79`) closure-backed `NSImage(size:flipped:drawingHandler:)` with a pre-rendered static 8-bit `CGImage` tile.
6. **Eliminate real production collection-switch stalls (`PredicateRuleSet` & `AppChipsRow`):**
   - **Smart collection `"Code"` (`PredicateRuleSet.swift:106–124`):** Store non-sensitive `contentShape` classification bits in `HistoryRow` (`HistoryIndex.swift:60–93`) so evaluating smart collections never faults `.image` `ClipboardBlob`s on `mainContext` and never blows through `PreviewTextCache`'s 1,024-entry FIFO cap.
   - **`AppChipsRow.swift:49–52` (`installedAppName`):** Memoize `NSWorkspace.urlForApplication` + `FileManager.displayName(atPath:)` by `bundleID` (invalidate on workspace app launch/terminate notifications).
   - *(Harness fix: throttle `startUITestCommandPolling()` in `AppDelegate+UITest.swift:192–202` or use `DispatchSourceFileSystemObject` instead of 50 Hz `contentsOfDirectory` polling!)*

#### M2 — Mac Right-Click Clip Menu (`json_512KB` `74.18 ms → < 8 ms`, `0 ms` hover block)
1. **Lazy `Paste As` / `Copy As` submenus + guarded single-pass `StructuredPaste.offered` (`ClipboardCard+ContextMenuRows.swift:150, 198`):**
   - **Optimal fix:** Populate `Paste As` / `Copy As` submenu items lazily inside `NSMenuDelegate.menuNeedsUpdate(_:)` when the user actually hovers those submenus — making top-level right-click **O(1) (< 3 ms)** even on 1 MB JSON/HTML, with zero global cache surface!
   - If any short-lived cache is retained for `StructuredPaste` or `EntityDetector`, **enforce all security guardrails**:
     - Check `isHistoryLockedNow()`, `!concealment.isConcealed`, and `StructuredPaste.isEligible` **before** reading or writing any cache.
     - **Never** cache secrets, `alwaysCovered`, NSFW, or pending clips.
     - Key strictly on `(item.id, blob.nonce, richNonce, detectedLanguage)` (never bare `contentHash`), and register the cache in `StorageCachePurge.clearPlaintextMemos()`.
2. **True off-main barcode decryption (`ClipboardCard+ContextMenuRows.swift:387–391`):**
   - Do **NOT** fault `item.blob` on `@MainActor` inside `menuWillOpen`. Pass ONLY `(itemID, container)` into a background `ModelContext` (or Phase-A `StorageService` DTO), capture `BarcodeDetector`'s generation token **before** decrypting, keep decoding routed through `PestoImageDecoder.xpc` (ADR 0019), and re-verify `!isContentCovered && !isHistoryLockedNow()` on `@MainActor` before inserting menu rows.
3. **Eliminate remaining synchronous right-click stalls:**
   - Cache `AIAvailability.current` + `AppleIntelligenceClient.supportsVision` (invalidate on account/settings change).
   - Never run blocking `FileManager.default.fileExists` synchronously on `@MainActor` inside `computeRevealableFiles()` (especially hazardous for iCloud Drive / SMB mounts); resolve asynchronously or lazily on submenu/hover.
   - Audit `MarkDotsMenuItemView` hover tracking so mouse-moved events never trigger full-menu relayout, and ensure `HoverCardHost.shared.dismiss()` completes synchronously before `NSMenu.popUpContextMenu`.

#### M3 — Mac Arrows (`30–33 ms → < 16.7 ms`), Cold First Open (`276.8 ms → < 95 ms`), & Lock→Unlock (`72.6 ms → < 35 ms`)
- **Arrows:** Isolate `focusedID` into a per-card Equatable token so only the **2** affected cards rebuild per step, and coalesce `ShelfBackground`'s `MeshGradient` wash during `benchArrowHold`.
- **Cold First Open (`276.8 ms`):**
  - **Security prerequisite:** Fix existing privacy gaps in `ShelfPrewarm.swift:46–66` (check `LockedCollections.current()`, `isContentCovered`, `!item.isNSFW && !item.isAlwaysCovered`) **before** moving prewarm earlier!
  - Trigger `ShelfPrewarm` ~1.5 s post-launch (instead of 5 s) and warm top-200 clips first + tail asynchronously.
- **History Lock → Unlock (`72.6 ms`):** Materialize top-100 visible clips first (`< 15 ms` paint), then build the tail search arena on the next runloop turn.

#### M4 — Mac Steady-State Memory + `PestoImageDecoder.xpc` (`183 MB → < 140 MB` total)
1. **Fix `ThumbnailCache.swift:45` real byte-cost accounting (X1)** and evict offscreen thumbnails beyond ±40 cards when the shelf closes (or after a 15 s one-shot idle timer).
2. **Fix `PestoImageDecoder.xpc` (`32.0 MB`):**
   - Wrap decode work in `autoreleasepool` inside `Sources/ImageDecoder/ImageDecoderService.swift`.
   - Set `MallocLargeCache = "0"` in `Sources/ImageDecoder/Info.plist` so multi-MB temporary decode buffers return to the OS immediately.
   - Add a ref-counted 30 s idle disconnect in `XPCHelperChannel.swift:51–145` (safe under ADR 0019 fail-closed Strict mode — reconnects cleanly on next decode) to reclaim the full `32 MB` when idle.
3. **Note on `PreviewTextCache`:** `entries` is already capped at `≤ 500` chars per clip (~1 MB total), whereas `metadataEntries` and `embeddingEntries` are the 10k-capped structures — monitor those instead of over-optimizing `entries`.

#### M5 — Mac Quick Look Scrub (`26 ms`) & Drag Lift (`1.69 ms`)
- **Quick Look (`QuickLookPreviewController.swift:126`):** Move `blob.decryptedData()` + `PrivateFile.write` into a cancellable detached task with a generation counter so held-arrow scrubbing over 25 MB Retina PNGs/PDFs cancels skipped clips cleanly (re-checking Lock & `!isContentCovered` before presenting).
- **Drag Lift (`1.69 ms` on 7.1 MB PNG):** **Deferred** — already 10× inside a 16 ms frame; lazy cross-actor drag adds Lock/secret/SwiftData risk without measurable user gain.

---

### iOS & iPadOS Optimizations — How to Improve Every Measured Mobile Metric

#### I1 — iOS ProMotion 120 Hz Scroll (`31.59 ms/s → < 5 ms/s`, `115+ fps`, `193 MB → < 140 MB`)
1. **Remove `.scrollPosition(id: $position)` + `.scrollTargetLayout()` from `LibraryGrid` (`Sources/Mobile/LibraryGrid.swift:33, 77, 83, 222`):**
   - Mutating `@State position` on every row crossing rebuilds `LibraryGrid.body`, `visibleCollectionBadgesByID`, `listingKey`, `listCommandActions`, and `HorizontalSelectAttachment.updateUIView` at 120 Hz.
   - **Fix:** Use `ScrollViewReader` + `.onScrollPhaseChange` (flush scroll anchor only on `.idle`). **Expected win: -40% to -55% scroll CPU & hitches.**
2. **Apply X1 (`ThumbnailCache` 9× byte-cost fix), X2 (iOS zero-PNG decode + `preparingForDisplay()`), X3 (`CardFootLineView` no `ViewThatFits`), and X4 (`FileSpecimenIcon` Light-only shadow).**
3. **Gate `.onScrollVisibilityChange(threshold: 0.01)` to animated cards only (`Sources/Mobile/ClipCard.swift:173`):**
   - Currently attached to **100%** of iOS cards when only ~5% are animated GIFs!
4. **Pre-render `.fit` picture backdrops (`Sources/Mobile/CardFillFaces.swift:84–91`):**
   - Drop live `.blur(radius: 14)` + `.drawingGroup(opaque: true)` during scroll; use memory-only 10 px bitmap backdrop inside `ThumbnailCache.Entry` (same security guardrails as M1.4).
5. **Kill `@MainActor` `SHA256` + `UIImage(data:)` in `ItemFootLineView.swift:44, 64–72`:**
   - Key decoded, `preparingForDisplay()`-warmed `UIImage` cache in `SourceAppCatalogStore` by `(bundleID, revision/count)` for O(1) lookup.
6. **Fix BOTH GIF playback paths (`AnimatedPicture.swift` in LibraryGrid AND `StreamingGIFView.swift` in Keyboard):**
   - `AnimatedPicture.swift:148` already uses `.default` mode and `10–30 fps`, **but `handleTick` still decodes on `@MainActor` without `preparingForDisplay()`** — move frame decode + `preparingForDisplay()` onto a serial background queue and cache frame delays.
   - `StreamingGIFView.swift:79, 102–159` (Keyboard): switch `CADisplayLink` from `.common` → `.default` mode, cap `preferredFrameRateRange` to `8...24 fps`, decode + `preparingForDisplay()` on a serial background queue, and cache frame delays.
7. **Card-level diff hygiene (`ClipCard.swift`, `ClipCardFace.swift`, `CardMediaState.swift`):**
   - Compute only `bodyText` OR `bodyParagraphs` (not both, in both `ClipCardFace.swift:186` and `QuickInsertCardFace.swift:189`).
   - Read `item.metadata` Mutex once per render; defer `CardAccessibility` string building unless `UIAccessibility.isVoiceOverRunning`; remove `collections` array comparison from `ClipCard.==`.
   - **Refined `ActivityGate` policy:** NEVER block `ThumbnailCache` hits for 250 ms during fast flicks (that causes blank-card flashes!); cap concurrent *cache-miss* decode tasks instead (`maxConcurrentDecodes = 2` while scrolling).

#### I2 — iOS Cold Launch (`+296 ms`: `0.648 s → 0.944 s` → Target `< 0.72 s`)
- Fetch and display the newest **60 clips** first (`fetchLimit = 60`, painting the first screen in `< 40 ms`), then hydrate the remaining `1,140` clips + full `HistoryIndex` + `pruneHistory` asynchronously right after first frame commits.
- **Security guardrail:** Gate top-60 display behind `!isHistoryLockedNow()` and filter `timedExpiry == nil || timedExpiry > .now` so locked history or expired credentials can never flash on screen!

#### I3 — iOS Delete + Undo RAM (`205.6 MB → < 150 MB`) & Warm Resume Drift (`+6.2 MB/cycle → 0 MB`)
- **True Root Cause of Delete + Undo (`205.6 MB`):** `HistoryStore.swift:368–487` *already* performs incremental single-item updates! The actual causes of `205.6 MB` are:
  1. `StorageService.deleteItems` (line `484`) and `restore` (line `153`) call `StorageCachePurge.clearPlaintextMemos()`, nuking all 1,200 cached previews for a 1-clip mutation and forcing mass re-decryption.
  2. `narrowQuickInsert` (`MobileAppState+QuickInsert.swift:410`) immediately fires un-debounced `startQuickInsertWrite()` + `writeWidget()` (opening 4 `ModelContext`s) right before Undo triggers a second wave.
  3. `ThumbnailCache` 9× undercount (X1) + un-reset `StorageService.modelContext`.
  - **How to Fix:** Evict only the deleted clip IDs from preview memos (keep full `clearPlaintextMemos()` for Clear History / History Lock!), keep immediate `narrowQuickInsert` + add immediate `narrowWidget(removing:)` for instant privacy stripping, debounce **ONLY** the subsequent full backfill by `2.0 s` (flushing on `.background`), and use ephemeral `ModelContext`s (P0.1).
- **True Root Cause of Warm Foreground Resume (`+6.2 MB/resume`, `2.04 s` CPU):**
  1. `.inactive` → `.background` → `.active` transitions **triple-fire** `QuickInsert` writes (`PestoMobileApp.swift:55`, `MobileAppState+Actions.swift:540`, `MobileAppState+QuickInsertPictures.swift:59`).
  2. Every background/foreground cycle drops and reloads the entire `SimilarityIndex` from scratch (`StorageService+Similarity.swift:49–99`) on long-lived `StorageService.modelContext` with no `rollback()`. *(Note: `pruneHistory()` is already throttled to 1 hr.)*
  - **How to Fix:** Coalesce lifecycle hooks with dirty-flag tracking so no-op foreground switches do 0 snapshot writes, keep `SimilarityIndex` resident across normal background/foreground switches (purging immediately on History Lock, Clear History, or `didReceiveMemoryWarning`), and use ephemeral `ModelContext`s (or `rollback()`) when building `SimilarityIndex`.

#### I4 — iOS Live Search (`4.45 s`), Edit Clip (`3.36 s`), Tap-to-Copy, Collection Switch, Heavy JSON Long-Press (`2.08 s`), & Rotation
- **Live Search:** 60 ms search query debounce + I1's `LibraryGrid` fix.
- **Tap-to-Copy:** Move `flashedClipID` / `copyCount` observation to a tiny per-card flash overlay so tapping one card never invalidates the whole grid twice.
- **Edit Clip:** Defer storage re-encryption & sidecar backfill until after `ClipDetailView` finishes its dismiss animation.
- **Heavy JSON Long-Press (`CardMenu.swift:12–53`):** Same lazy/guarded `StructuredPaste` + `EntityDetector` + `AIAvailability` fix as macOS M2 (with identical secret/Lock/purge guardrails).
- **Rotation / iPad Split View:** Keep stable `ClipCard` identities across column-count changes so `ThumbnailCache` entries stay warm.

---

### Real `PestoKeyboard.appex` Optimizations — How to Make Keyboard Launch Feel Instant

#### K1 — Cut Cold `.appex` Launch (`534 ms → < 220 ms`)
- **True Root Cause:** `viewDidLoad` is only `12.2 ms` and `open()` is `11.3 ms` — **~480 ms is cold `dyld` + process launch** because `PestoKeyboard` links monolithic `PestoCoreFramework` AND compiles `InboxItemReader.swift` (`Pesto.yml:469`), forcing `dyld` to eagerly load **`SwiftData` (75 files), `CoreData`, `Vision`, `NaturalLanguage`, `FoundationModels`, `AVFoundation`, `LocalAuthentication`, `CoreSpotlight`, and `CoreText`** before `main()` even runs!
- **How to Fix:**
  1. **Split `PestoExtensionCore.framework`:** Extract the tiny crypto + `QuickInsert` + `Widget` + `CardSpecimen` + `Shared` types needed by extensions into a lean `PestoExtensionCore.framework` with **zero** `SwiftData`, `CoreData`, `Vision`, `NaturalLanguage`, `AVFoundation`, `LocalAuthentication`, or `CoreSpotlight` linkage (lazy-load `FoundationModels` only when Keyboard Ask is tapped).
  2. **Split `InboxItemReader.swift`:** Keep video/PDF (`AVFoundation` / `PDFKit`) helpers strictly inside `PestoShare`, out of `PestoKeyboard`.
  3. **Keep `.quiet` skeleton guard (`KeyboardRootView.swift:148–157`)** and **skip UIKit frame-0 shell** (`viewDidLoad` is already 12.2 ms; trimming `dyld` is the real 250–300 ms win!).

#### K2 — Cut Warm Re-Open (`26.8 ms → < 12 ms`) & Zero-Retention Security (ADR 0022)
- **Measured truth:** iOS keeps `PestoKeyboard.appex` alive between opens (`age = 12.4 s, 24.8 s`) but creates a fresh `KeyboardViewController` each time. On warm opens under thermal load: `keyFetch` (`7.1 ms`) + `fileOpen` (`14.7 ms`) + `menuBuild` (`4.3 ms`) + `predecode6` (`10.4 ms` when top-6 are images) = `~37 ms`.
- **How to Fix (100% ADR 0022 Compliant):**
  1. **Decouple `predecode6` from `commitOpened` (`KeyboardViewController+Opening.swift:44–46`):** Commit `model.menu` immediately after `menuBuild` (text/code/link/color cards appear in `~10–12 ms`) and decode the top 6 image thumbnails in parallel (`withTaskGroup` + `preparingForDisplay()`), pushing them into `KeyboardThumbnails.shared` as each finishes.
  2. **Zero-copy `SealedFileEnvelope.open` (`SealedFileEnvelope.swift:28, 35`):** Slice `nonce + ciphertext + tag` directly instead of copying the full 3 MB buffer twice (cuts both warm decrypt time and the `+10.0 MB` peak delta).
  3. **Coalesce the 3× Darwin notification storm (`MobileAppState+QuickInsert.swift:173–212`):** Emit **one** single Darwin notification after `QuickInsertFile`, `QuickInsertThumbStore`, and `QuickInsertGIFStore` finish writing so an open keyboard stops wiping `openedStamp` and re-decrypting 3× per copy burst.
  4. **Explicitly REJECTED — 30 s warm cache across `viewDidDisappear`:** Violates ADR 0022 because iOS suspends extension timers immediately on dismiss. Keep `viewDidDisappear` 100% zero-retention.

#### K3 — Fix `+4.4 MB` Per-Open RAM Growth (`19.7 → 23.0 → 24.1 MB`), UAF Hazard, & Post-Open Smoothness
1. **Fix `viewDidDisappear` cleanup (`KeyboardViewController.swift:187–208`, `KeyboardClipKey.swift:43`, `KeyboardRootView.swift:392`):**
   - Explicitly detach `UIHostingController` in `viewDidDisappear` (`host.willMove(toParent: nil); host.view.removeFromSuperview(); host.removeFromParent()`) — today SwiftUI skips committing `model.menu = empty` off-window, retaining `KeyboardClipKey`'s `@State loadedGIF` (up to 6 MB!).
   - Cancel `KeyboardClipKey.swift:43`'s detached GIF loading task via `withTaskCancellationHandler`, and track/cancel `KeyboardRootView.swift:392`'s untracked `Task`.
   - Note that `KeyboardViewController.swift:163` uses Swift 6 `isolated deinit` (which enqueues deallocation asynchronously onto `@MainActor`). Log `liveVCCount` across **10 consecutive opens** (not 3) to confirm whether RAM flattens after open #4 once `host` is detached and GIF tasks are cancelled.
2. **Fix `CFNotificationCenterAddObserver` UAF hazard (`KeyboardViewController.swift:488`):** Replace `Unmanaged.passUnretained(self)` with a weak-box token so a late Darwin callback after async `isolated deinit` can never dereference a dangling pointer.
3. **Keyboard card & media polish:**
   - Replace `ViewThatFits` in `CardFootLineView.swift:58–61` (X3), deduplicate `bodyText`/`bodyParagraphs` in `QuickInsertCardFace.swift:189`, fix opaque dark `QuickInsertCardFace.swift:69` & drop `.clear` shadow (`QuickInsertCardFace.swift:73–75`), add `.equatable()` to `KeyboardClipKey` and `QuickInsertCardFace`.
   - Fix `AppIconImages.swift:25–32` byte-for-byte `cached.data == data` comparison (key by `bundleID` + count/revision + `preparingForDisplay()`).
   - Fix `StreamingGIFView.swift:102–159` (`.default` mode, `8...24 fps`, serial-queue decode + cached delays).
   - Warm `KeyboardSearchIndex.rows` lazily off-main and keep it across `closeSearch()` until dismiss.

---

### Cross-Surface & Unbenchmarked Extensions Optimizations

#### E1 — Cut Cross-Surface Write Storm (`505.5 ms` QuickInsert + `88.9 ms` Widget → Target `< 60 ms` cold / `< 10 ms` warm)
- **#1 Bottleneck Found by Audit (`SensitiveContentDetector.swift:143–154`):** `detectAnywhere(in:)` splits every clip up to 32 KB (and OCR up to 100 KB) by line AND by word, running **10 ICU regexes per line + per word (~500,000 regex evaluations single-threaded across `RealisticSeed`!)** — AND image OCR/preview bypasses `QuickInsertCleanTextCache` on every rebuild!
- **How to Fix:**
  1. **Rewrite `SensitiveContentDetector.detectAnywhere(in:)`:** Combine into single-pass multiline regexes behind a fast ASCII/UTF-8 character prefilter (zero behavioral change — verify 100% pass on all `SensitiveContentDetectorTests`!).
  2. **Cache image OCR & share DTO pass:** Cache cleaned image OCR in `QuickInsertCleanTextCache`, parallelize clean-text scanning across cores in Phase B (P0.1), and share one Phase-A DTO read pass across QuickInsert and Widget selection. **Expected win: 5–10× speedup (`505.5 ms → < 50–80 ms` cold, `< 10 ms` warm)!**
  3. **Immediate strip + debounced backfill ONLY:** Keep immediate `narrowQuickInsert` + add `narrowWidget(removing:)` on every destructive/privacy event (Delete, Treat as Secret, Mark as Sensitive, Cover App, Lock Collection, Timed Expiry, Hide Clip Contents, Disable); debounce **only** the full backfill (`2.0 s` trailing edge, flushed on `.background`), and ensure hash-skipping includes lock, expiry, theme, surface, and source-app catalog state.

#### E2 — Unbenchmarked Extensions (`PestoAutoFill`, `PestoWidget`, `PestoShare`)
- **`PestoAutoFill` (`Sources/MobileAutoFill/AutoFillViewController.swift:15`):** Move `Self.loadSet()` off the main thread inside `prepareInterfaceForUserChoosingTextToInsert()` (present lightweight loading container immediately, populate asynchronously) so Keychain XPC + 3 MB decrypt never stalls sheet presentation.
- **`PestoWidget` (30 MB hard iOS Jetsam cap):** Decode tile images lazily at exact target pixel dimensions (`CGImageSourceCreateThumbnailAtIndex`) and link against lean `PestoExtensionCore.framework` (K1) to cut baseline Jetsam overhead.
- **`PestoShare` (`Sources/MobileShare/InboxItemReader.swift`):** Replace the blocking `DispatchSemaphore` (up to 2 s) in `syncVideoPosterPNG` with structured async `AVAssetImageGenerator.image(at:)` and downsample 48 MP HEIC photos via `CGImageSourceCreateThumbnailAtIndex` without allocating full uncompressed bitmaps.

---

## 6. Benchmark Harness Upgrades & 3-Tier Strategy

1. **Fix every harness distortion identified by the 4-expert audit:**
   - **Mac Scroll (`PerfSignposts.swift:116–132`, `scroll.swift:48`, `profile-scroll.sh`):** Buffer `PerfTimeline.record` in memory (flush on idle/exit) instead of sync `FileHandle.write()` on every 120 Hz frame; pace `scroll.swift` natively (not 90 Hz beat against 120 Hz); pass `SHELF_SURFACE=glass` explicitly on the Dark+Glass run!
   - **Mac `UITestCommandQueue` (`AppDelegate+UITest.swift:192–202`):** Replace 50 Hz `contentsOfDirectory` polling with `DispatchSourceFileSystemObject` (or 5 Hz during bench) so Time Profiler stops showing ~8% harness syscalls.
   - **iOS Light vs Dark (`MobileScrollPerformanceTests.swift`):** Prime `RealisticSeed` in a throwaway setup launch before measuring `test_02` (eliminates the `+19 MB` `RealisticSeedArt` static-cache handicap), equalize `iterationCount` between Light and Dark, and enforce `.nominal` thermal cooldown between scroll suites.
   - **CI & Budget Gates:** Switch `PestoBenchmarksCI` (`Pesto.yml:680`) from `Debug` to `Profile (-O)`; update `scripts/profile-scroll/check-budget.py` to gate on **Pesto-filtered p95 frame lifetime** and **worst single hitch ms**; fix `scripts/profile-scroll/scroll_cadence.py` so real hangs `>= 350 ms` aren't dropped as inter-sweep pauses; add noisy JPEG/HEIC payloads + 5,000-clip stress profile; replace XCUITest `XCTClockMetric` flows with app-emitted `os_signpost` intervals; add a disposable Simulator `PestoKeyboard` 10-open `liveVCCount` / RAM plateau gate.
2. **Tiered execution policy:**
   - **Tier 1 (PR CI, fast headless `-O`):** 5,000-clip search/predicate tests, real-blob context-menu build (`< 8 ms`), `SensitiveContentDetector` throughput & QuickInsert write-cap tests, `ThumbnailCache` byte-cost tests, and deterministic SwiftUI render-body count gates.
   - **Tier 2 (Pre-Release Dedicated Mac + Physical iPhone, `Profile -O`):** Light + Dark Glass (`SHELF_SURFACE=glass`) Mac scroll & shelf, Mac First Open, Mac Main+XPC Memory + Idle Wakeups, `ExtensiveMacBaselineBenchTests`, iOS Light + Dark scroll (post-primed seed, `.nominal` thermal), live `PestoKeyboard.appex` (`test_21`, 10 opens), plus Mac live right-click hover & Quick Look scrub.
   - **Tier 3 (One-Off Deep Instruments):** `Animation Hitches` + `Core Animation` offscreen passes, `Allocations` Mark Generation on `PestoKeyboard.appex` & `PestoWidget.appex`, `Time Profiler` under concurrent Sync + Scroll, `Energy Log` / `powermetrics`, and Apple **MetricKit (`MXMetricManager`)** on TestFlight betas.

---

## 7. Owner-Approved Behavioral Sign-Off & Non-Negotiable Security Gates

Before implementation begins, every item across all 4 waves was audited line-by-line for user-visible behavior and security impact. Every item **not** listed below is strictly internal (**0% visual, UX, or behavioral change**).

### 7A. Explicitly Approved Behavioral / Visual Nuances (Approved 2026-12-29)

1. **`.fit` Picture Backdrop (`M1.4`, `I1.4`):** Replace live GPU `.blur(radius: 14)` with a pre-rendered 10 px bitmap backdrop (same technique `PestoKeyboard` already uses; memory-only in `ThumbnailCache.Entry`, never generated for secrets/NSFW/`alwaysCovered`/pending/covered clips, Mac derived strictly from XPC-sanitized PNGs per ADR 0019). Update affected picture-card snapshots.
2. **Pause GIFs While Actively Scrolling (`M1.5`, `K3.4`):** Mac shelf (`AnimatedImageView`) and Keyboard (`StreamingGIFView`) pause GIF frame advances during active scroll/drag and resume immediately when scroll stops (matching iOS `LibraryGrid`'s `AnimatedPicture`).
3. **Mac `MeshGradient` Coalescing During Held Arrow Keys (`M3`):** Single arrow taps shift the shelf background tint immediately; continuous held Left/Right (`benchArrowHold`) coalesces background wash updates (~100 ms / on settle).
4. **Mac Right-Click `"Reveal in Finder"` (`M2.3` — Option A):** Keep synchronous `FileManager.fileExists` for local APFS volumes (zero behavior change on local files), skip synchronous probes on network/cloud mounts (SMB/iCloud Drive) and verify on click so right-clicking never freezes `@MainActor`.
5. **iOS Cold Launch Top-60 Hydration (`I2`):** Paint the newest 60 clips immediately (`fetchLimit = 60`), then hydrate clips 61–1,200 post-frame (~50–100 ms later). Strictly gated on `!isHistoryLockedNow()` and `timedExpiry == nil || timedExpiry > .now`.
6. **iOS Live Search 50–60 ms Typing Debounce (`I4`):** 50–60 ms trailing debounce on iOS search typing; clearing search (`×`) remains 0 ms instant.
7. **2.0 s Debounce on *Backfill Only* for `QuickInsert` / `Widget` (`I3`, `E1`):** Every destructive or privacy event (Delete, Treat as Secret, Mark as Sensitive, Cover App, Lock Collection, Timed Expiry, Hide Clip Contents, Clear History, Disable) remains **0 ms immediate** (`narrowQuickInsert` + new `narrowWidget`). Only full non-destructive backfills wait up to 2.0 s and **flush immediately on `.background`**.
8. **Keyboard Progressive Thumbs (`K2.1`) & Dark Card Fill (`K3.3`):** Text/code/link/color keyboard cards render immediately while top-6 image thumbnails decode in parallel right behind; `QuickInsertCardFace` Dark Mode uses the same opaque dark card surface as `PestoMobile` (replacing `Color.white.opacity(0.10)`). **`viewDidDisappear` stays 100% zero-retention (ADR 0022 — 30 s warm cache permanently rejected).**

*(Zero-change safeguards locked in:*
- *`X3` (`ViewThatFits` on Mac `ClipboardCard+MetaLine.swift` & iOS/Keyboard `CardFootLineView.swift`): preserve the exact 5-step graceful degradation cascade — including **ADR 0015 Differentiate Without Color** mark shapes — via deterministic width-matched candidate selection, verified against all 176 Mac snapshots.*
- *`X4` (`FileSpecimenIcon.swift` Light-mode shadow): pre-rasterize/cache the stationery icon `CGImage` by `(family, ext, variant, dark, highContrast, size)` instead of removing the shadow — **100% pixel-identical, 0 offscreen shadow passes**.)*

### 7B. Non-Negotiable Security & Behavior Verification Gates (Every Batch)

- **ADR 0002 (At-Rest Encryption):** `OnDiskEncryptionTests` green; `HistoryRow.contentShape` stores only a non-sensitive bitmask (zero plaintext); no new plaintext files or Spotlight indexing.
- **ADR 0003 (Secrets & Cover):** Never cache secrets, `alwaysCovered`, NSFW, or `analysisPending` clips in context-menu (`StructuredPaste`/`EntityDetector`) or backdrop caches; fix `ShelfPrewarm.swift:46–66` (`LockedCollections`, `isContentCovered`, `!isNSFW`, `!isAlwaysCovered`) **before** moving prewarm earlier; register every new plaintext/derived cache in `StorageCachePurge.clearPlaintextMemos()` and test purge on History Lock & Clear History.
- **ADR 0019 (XPC Media Isolation):** Mac thumbnails, backdrops, and off-main barcode decodes remain routed through `PestoImageDecoder.xpc`; ref-counted idle XPC disconnect preserves fail-closed Strict policy.
- **ADR 0021 / 0022 / 0023 (Extensions & App Groups):** `ExtensionBoundaryTests`, `ExtensionBinaryNetworkTests`, and `EntitlementsTests` green; `PestoExtensionCore.framework` adds zero network or SwiftData linkage to any extension; `PestoKeyboard` `viewDidDisappear` keeps 100% zero-retention; `QuickInsert`/`Widget` hash-skip includes lock, expiry, theme, surface, and source-app catalog state.
- **Zero Deadlocks / UAF:** `P0.1` Phase A runs synchronously on `StorageService` with **0 `await`s** (never awaits `@MainActor`) and copies `_PFExternalReferenceData` into contiguous `Data`; Phase B runs off-actor with a generation guard; `KeyboardViewController.swift:488` uses a weak-box Darwin observer token.
- **Regression Parity:** All existing Mac snapshots (only picture-backdrop snapshots updated per #1), `PestoRegressionTests`, `PestoCoreTests`, `PestoTests`, `PestoMobileTests`, and `PestoMobileUITests` must pass, plus new planted-defect/regression tests for every batch.

---

## 8. 6-Batch Non-Conflicting Implementation Blueprint (All 4 Waves)

| Batch | Scope & Files Touched | Items Included | Required Verification Gate |
|---|---|---|---|
| **Batch 1 — Core Stability & Memory Foundation** | `Core/Storage`, `Core/Imaging`, `Core/Paste`, `Core/Security` | **P0.1** (Two-Phase DTO SwiftData serialization), **X1** (`ThumbnailCache` 9× `@3x` byte-cost fix), **X2** (iOS zero-PNG decode + off-main `preparingForDisplay()`), **E1** (`SensitiveContentDetector.detectAnywhere` single-pass rewrite + OCR cache + parallel Phase B) | Stress delete-vs-read test (0 `SIGTRAP`), `SensitiveContentDetectorTests`, `ThumbnailCacheTests`, `OnDiskEncryptionTests`, `PestoCoreTests` |
| **Batch 2 — Cross-Platform Shared Components** | `Sources/Shared/`, `Sources/MobileShared/`, `ClipboardCard+MetaLine.swift` | **X3** (parity-preserving `ViewThatFits` replacement on Mac `MetaLine` + iOS/Keyboard `CardFootLineView`, ADR 0015 intact), **X4** (cached `CGImage` rasterization for `FileSpecimenIcon` — 100% pixel-identical) | All 176 Mac snapshots (0 pixel diffs!), iOS card layout & VoiceOver/AX size tests |
| **Batch 3 — Mac Shelf, Context Menu, Memory & XPC** | `Sources/Features/Grid/`, `Sources/App/ShelfPrewarm.swift`, `Sources/ImageDecoder/` | **M1** (quantized `ShelfScrollTrigger`, slim `ClipboardCard`/`GridView`, Solid + Liquid Glass `.shadow` path, 10 px `.fit` backdrop, layer-backed scroll-paused GIFs, `HistoryRow.contentShape`, memoized `AppChipsRow`), **M2** (lazy `Paste As`/`Copy As`, off-main `(itemID, container)` barcode decrypt, Option-A `Reveal in Finder`), **M3** (arrows + `MeshGradient` coalesce, privacy-fixed early `ShelfPrewarm`, top-100 fast unlock), **M4** (`PestoImageDecoder.xpc` `autoreleasepool` + `MallocLargeCache=0` + idle disconnect), **M5** (async Quick Look scrub) | `ExtensiveMacBaselineBenchTests`, `bench-scroll.sh` (Light + `SHELF_SURFACE=glass`), `bench-shelf.sh`, `check-memory-budget.sh` (`< 140 MB` total), ADR 0003/0019 Lock & XPC tests |
| **Batch 4 — iOS & iPadOS 120 Hz Scroll, Launch & Memory** | `Sources/Mobile/` | **I1** (remove `LibraryGrid` `$position`, gate `.onScrollVisibilityChange` to animated cards, 10 px `.fit` backdrop, O(1) `ItemFootLineView` icon cache, off-main `AnimatedPicture` decode), **I2** (top-60 fast cold launch, Lock + `timedExpiry` gated), **I3** (selective memo purge on Delete+Undo + immediate `narrowQuickInsert`/`narrowWidget` strip + 2 s debounced backfill + Warm Resume coalesce & `SimilarityIndex` retention), **I4** (50–60 ms search debounce, per-card flash overlay, post-dismiss Edit save, guarded `CardMenu`, rotation stability) | `PestoMobileTests`, `PestoMobileUITests`, physical iPhone `bench-ios-device.sh` (`< 5 ms/s`, `< 150 MB`, `0 MB` resume drift) |
| **Batch 5 — `PestoKeyboard.appex` & Extensions** | `Pesto.yml`, `Sources/ExtensionCore/` (new), `Sources/MobileKeyboard/`, `Sources/MobileAutoFill/`, `Sources/MobileShare/`, `Sources/Widget/` | **K1** (split lean `PestoExtensionCore.framework` + split `InboxItemReader` → `< 220 ms` cold), **K2** (non-blocking parallel `predecode6`, zero-copy `SealedFileEnvelope.open`, 1× coalesced Darwin notification, strict ADR 0022 zero-retention), **K3** (detach `UIHostingController`, cancel detached GIF task, weak-box Darwin observer, opaque dark `QuickInsertCardFace`, off-main scroll-paused `StreamingGIFView`), **E2** (async `PestoAutoFill`, async `PestoShare` video/48 MP photo, exact-pixel `PestoWidget`) | `ExtensionBoundaryTests`, `ExtensionBinaryNetworkTests`, `EntitlementsTests`, physical iPhone `test_17` & 10-open `test_21` (`liveVCCount`, flat RAM), Release iOS + Mac builds |
| **Batch 6 — Benchmark Harness & CI Guardrails** | `scripts/`, `Pesto.yml`, `PerfSignposts.swift`, `AppDelegate+UITest.swift`, `MobileScrollPerformanceTests` | Buffered `PerfTimeline`, native `scroll.swift` pacing, `SHELF_SURFACE=glass`, 5 Hz/`DispatchSource` `UITestCommandQueue`, primed iOS seed + `.nominal` thermal cooldown, `PestoBenchmarksCI` `-O`, `check-budget.py` p95/worst-hitch gate, `scroll_cadence.py` `>= 350 ms` hang fix, `os_signpost` intervals, disposable Simulator 10-open keyboard leak gate | `scripts/bench-ci.sh` + final Tier 2 Mac & physical iPhone before/after comparison |
