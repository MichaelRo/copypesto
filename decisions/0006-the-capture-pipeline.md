# 0006. The watcher polls on an input-driven timer, a copy shows at once and waits for its full verdict before revealing pixels, and ingest is bounded

Status: Accepted

## Context
`NSPasteboard` posts no notification when it changes, only `changeCount`, so a Mac clipboard manager must poll. Copies
nearly always follow user input, allowing adaptive polling without wasting idle CPU. Judging large text and pictures
(on-device screening, OCR, secret scan) takes hundreds of milliseconds, yet a copy must land on the shelf quickly
without ever flashing an explicit picture or a photo of a credit card before its verdict finishes. Ingest must also be
strictly bounded by bytes, pixels and decodes.

## Decision
**Input-driven polling (Mac).** `PasteboardWatcher` uses a `DispatchSourceTimer` on its own serial queue (never a
runloop `Timer`, which stalls under modal panels). With `start(adaptive: true)`, `PollPolicy.period(secondsSinceInput:)`
polls at 60 ms for 3 s after the last keyboard/pointer event (`CGEventSource.secondsSinceLastEventType`, no permission
needed), 200 ms up to 30 s, and 500 ms thereafter. Overlapping ticks return immediately so copies stay ordered.

**Card-first ingest and verdict-gated display.** Pictures and text over 100,000 bytes
(`IngestAnalysisInput.backgroundTextBytes`) save immediately with `ClipboardItem.analysisPending = true`, then run
`startAnalysis` (at most two concurrent `analysisSlots`) and finalize in `finishAnalysis`. Shorter text, links, colors
and files are judged synchronously before save.
- While pending, no preview, OCR text, search vector, backup entry, sync record or `last-item.json` entry is written.
  `CardConcealment.waitsForVerdict` covers pending text with an opaque "Checking" face and covers pending pictures with
  a quiet `photo` placeholder (no words, no spinner) while either the content filter screens pictures or OCR secret
  scanning will run (`readsPictureText`). `finishNSFWCheck` records the screener flag immediately, but only
  `finishAnalysis` clears `analysisPending` after OCR and the secret scan finish (ADR 0003).
- No pixels are decoded for a covered or waiting card on Mac or iOS; paste still works immediately (ADR 0003).
- A browser GIF is fetched only after its still passes screening, and the downloaded GIF is screened before replacing
  the still (ADR 0005). A verdict only adds flags; a flagged clip stays flagged.
- Clips pending at quit resume at next launch (`resumePendingAnalysis`). Nothing suspends between the final duplicate
  check and insert.

**Strict ingest bounds.**
- **Bytes (`ClipSizePolicy`):** text/URL clips up to 10 MB (`maxTextBytes`); pictures and other data up to 100 MB
  (`maxOtherBytes`). Oversized copies are refused (`ClipSizePolicy.TooLarge`) with a two-minute shelf banner, never
  truncated.
- **Pixels & decoding isolation:** nothing decodes above `ImageDownsampler.maxDecodedPixels` (24 MP) at full size;
  untrusted decodes run in the networkless sandboxed `PestoImageDecoder.xpc` helper on macOS and with strict in-sandbox
  bounds on iOS (ADR 0019).
- **Deduplication & parallel picture passes:** at ingest, PNGs run three bounded passes in parallel (interlaced PNGs
  sequentially to bound peak memory): (1) 8×8 perceptual hash nominating at most 5 candidates within Hamming distance 5
  among the newest 50 pictures, (2) sealed `PictureFingerprint` (ADR 0002) ruling out lookalikes without full decodes,
  and (3) sealed `PictureSignals` (`PictureSignalReader`: `{Exif}UserComment == "Screenshot"` → screenshot, camera
  exposure/aperture/lens → photo, and a ≤ 32 px alpha coverage check ≥ 2% → transparent; never storing camera make/model
  or location). Full `pixelDigest` comparison runs only for remaining nominees (at most 5 decodes).
- **OCR:** `.accurate` on-device Vision OCR on a detached utility task after deduplication; first 500 chars sealed as
  preview, up to 100,000 UTF-8 bytes sealed in `RecognizedTextStore` unless a secret is found (ADRs 0002, 0003).
- **Secret scan:** scans the full accepted text up to `maxTextBytes` (10 MB) in 50,000-byte windows and full OCR text up
  to 100,000 bytes (ADR 0003).

## Consequences
- Copy-to-card stays within the 200 ms budget (`make bench-latency copy`) while lookalike 5K screenshots avoid 250–600 ms
  full decodes.
- Pending pictures show the quiet placeholder until both screening and OCR secret scan finish (hundreds of milliseconds),
  closing the window where a card photo or explicit image could flash on screen or sync prematurely.
- `PictureSignals` lets screenshots from chats/AirDrop stay uncropped and transparent logos render cleanly on the card
  ground across all surfaces (ADR 0015).
- Tests: `PollPolicyTests`, `WatcherPerformanceTests`, `CardFirstIngestTests`, `IngestConcurrencyTests`,
  `CopyLatencyPerformanceTests`, `ClipSizePolicyTests`, `ImageDownsamplerTests`, `LargePictureMemoryTests`,
  `LookalikeDedupeTests`, `PictureFingerprintTests`, `PictureSignalsTests`, `OCRLargePictureAccuracyTests`.

## Docs affected
`Sources/Core/Pasteboard/CLAUDE.md`, `Sources/Core/Storage/CLAUDE.md`, `docs/perf/budgets-2026-10.md`,
`docs/testing.md`, `docs/design/ios-library.md`, `docs/feature-reference.md`.
