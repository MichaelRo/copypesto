# 0019. Dual sandboxed macOS XPC helpers isolate remote media and untrusted local decoding, and iOS bounds all in-sandbox decodes

Status: Accepted

## Context
Pesto for macOS (`net.copypesto.pesto`) is distributed outside the Mac App Store (Developer ID + notarized) and runs
unsandboxed so it can register global hotkeys, paste via Accessibility (`CGEvent`), read file clips, and hold login
Keychain keys (`blobKey`, `syncKey`, `backupKey`, `deviceID`). Running remote network fetches (`URLMetadataFetcher`,
`BoundedDownload`, `RemoteGIFFetcher`) or untrusted media parsers (`ImageIO`, `CoreSVG` via `NSImage`, `CGPDFDocument`)
inside that unsandboxed main process would expose Keychain keys, the SwiftData store, decrypted memory, user files and
Accessibility privileges to a parser or network vulnerability.

On iOS/iPadOS, Apple does not permit embedded `.xpc` services; every iOS target already runs inside the iOS App Sandbox
with per-extension Keychain access groups, and `SVGThumbnail` returns `nil` on iOS, requiring strict pixel, byte and
frame bounds on every in-sandbox decode path.

## Decision
- **Dual Sandboxed macOS XPC Services (`Contents/XPCServices/`):**
  1. **`PestoMediaHelper.xpc` (`net.copypesto.pesto.media-helper`):** entitled with `com.apple.security.app-sandbox =
     true` and `com.apple.security.network.client = true` only. Performs remote link previews, HTML head scraping,
     remote GIF downloads, SSRF checks and downsampling of remote bytes (ADR 0005). Never receives local clipboard data
     or local files.
  2. **`PestoImageDecoder.xpc` (`net.copypesto.pesto.image-decoder`):** entitled with `com.apple.security.app-sandbox =
     true` only (**no** `network.client`, no filesystem access, no Keychain access groups, no App Group). Performs all
     local untrusted `ImageIO`, `CoreSVG` (`NSImage`) and `CGPDFDocument` decoding and probing. Removing `network.client`
     prevents a compromised local media parse from exfiltrating clipboard content or making external `CoreSVG` fetches.
- **Flat `NSSecureCoding` Protocol & Fail-Closed Guarantee:**
  - Both XPC protocols accept and return only flat `NSSecureCoding` primitives (`NSData`, `NSString`, `NSNumber`, `BOOL`)
    with explicit byte caps and per-request timeouts.
  - Inside a bundled macOS `Pesto.app`, if either helper crashes or fails to connect, the main process **fails closed**
    (returns `nil` / throws) and never falls back to unsandboxed in-process networking or decoding; `launchd` respawns a
    clean helper on the next request.
  - In-process execution remains active only for iOS (already App-Sandboxed) and unbundled `swift test` binaries.
- **Residual Sandbox Caveat:**
  - macOS App Sandbox does not block `com.apple.pasteboard.1` mach-lookup by default. XPC isolation protects Pesto's
    Keychain keys, SwiftData store, decrypted history in memory, user filesystem, Accessibility (`CGEvent`), and — via
    the networkless `PestoImageDecoder.xpc` — outbound network exfiltration from local decoding. Docs state this boundary
    accurately without overclaiming.
- **Core & iOS Decode Hardening:**
  - `PerceptualHasher.pixelDigest` checks header dimensions with `multipliedReportingOverflow` before decoding pixels.
  - `ImageDownsampler.boundedImage` fails closed (`nil`) when header dimensions are missing or non-positive.
  - `ImageDownsampler.pdfThumbnailPNG` enforces byte limits and finite positive `cropBox` bounds, and
    `ImageDownsampler.opensAsPDF` (called with `CollectionFilePolicy.maxPayloadBytes`) enforces byte limits, positive
    page count and `!isEncrypted`.
  - iOS `ItemProviderCapture` routes image conversion through the streaming file-URL overload
    `ImageDownsampler.thumbnailPNG(contentsOf:maxPixel:)`, and `GIFFrames.decode` caps frame count at 2,000.

## Consequences
- Compromise of `URLSession`, `ImageIO`, `CoreSVG` or `CGPDFDocument` on macOS is confined to an ephemeral App-Sandboxed
  XPC process with no Keychain keys, no SwiftData store and (for local decoding) no network access.
- All macOS build, signing, benchmark and release scripts must sign `Contents/XPCServices/*.xpc` with their entitlements
  before signing `Pesto.app`.
- iOS untrusted decoding remains in-process inside the iOS App Sandbox with strict pixel, byte and frame bounds.

## Docs affected
`decisions/README.md`, `docs/guide/privacy-and-security.md`, `docs/development.md`, `README.md`, `AGENTS.md`.
