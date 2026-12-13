# 0124. Sandboxed XPC isolation for remote media and untrusted decoding

Status: Accepted

## Context
Pesto for macOS (`net.copypesto.pesto`) is distributed outside the Mac App Store (Developer ID + notarized) and runs unsandboxed so it can register global hotkeys, paste via Accessibility (`CGEvent`), read arbitrary file clips, and hold login Keychain keys (`blobKey`, `syncKey`, `backupKey`, `deviceID`).

Previously, both remote network fetches (`URLMetadataFetcher`, `BoundedDownload`, `RemoteGIFFetcher`) and untrusted media decoding (`ImageIO` `CGImageSource`, `CoreSVG` via `NSImage(data:)`, and `CGPDFDocument`) ran inside that unsandboxed main process. A parser or network vulnerability in any of those frameworks could expose Pesto's Keychain items, SwiftData store, decrypted history in memory, user files, or Accessibility privileges.

On iOS and iPadOS, Apple does not permit arbitrary embedded `.xpc` services (`Contents/XPCServices/` is macOS-only). Every iOS target (`PestoMobile`, `PestoShare`, `PestoAutoFill`, `PestoKeyboard`, `PestoWidget`) already runs inside the iOS App Sandbox with per-extension Keychain access groups, and `SVGThumbnail` returns `nil` on iOS. However, our audit found five shared `Core` and `PestoMobile` decode-bounding gaps (`PerceptualHasher.pixelDigest` decoding before dimension checks, `ImageDownsampler.boundedImage` falling back to an unbounded decode, `pdfThumbnailPNG`/`opensAsPDF` lacking byte and `cropBox` bounds, `ItemProviderCapture` calling `UIImage(data:)`, and `GIFFrames.decode` lacking a frame-count cap).

## Decision
- **Dual Sandboxed macOS XPC Services (`Contents/XPCServices/`):**
  1. **`PestoMediaHelper.xpc` (`net.copypesto.pesto.media-helper`):** Entitled with `com.apple.security.app-sandbox = true` and `com.apple.security.network.client = true` only. Handles remote link previews, HTML head scraping, remote GIF downloads, SSRF checks, and downsampling of those remote bytes. Never receives local clipboard data or local files.
  2. **`PestoImageDecoder.xpc` (`net.copypesto.pesto.image-decoder`):** Entitled with `com.apple.security.app-sandbox = true` only (**no** `network.client`, no filesystem access, no Keychain access groups, no App Group). Handles all local untrusted `ImageIO`, `CoreSVG` (`NSImage`), and `CGPDFDocument` decoding and probing. Separating the local decoder from `network.client` prevents a compromised local image/SVG/PDF parse from exfiltrating local clipboard content over the network and closes external-fetch concerns in `CoreSVG`.
- **Flat `NSSecureCoding` Protocol & Fail-Closed Guarantee:**
  - Both XPC protocols accept and return only flat `NSSecureCoding` primitives (`NSData`, `NSString`, `NSNumber`, `BOOL`) with explicit byte bounds and per-request timeouts.
  - When running inside a bundled macOS `Pesto.app`, if either XPC helper crashes or fails to connect, the main process **fails closed** (returns `nil` / throws) and never falls back to unsandboxed in-process networking or decoding; `launchd` respawns a clean helper on the next request.
  - In-process execution remains the default only for iOS (which is already App-Sandboxed) and unbundled `swift test` binaries.
- **Residual Sandbox Caveat:**
  - macOS App Sandbox does not block `com.apple.pasteboard.1` mach-lookup by default. XPC isolation protects Pesto's Keychain keys, SwiftData store, decrypted history in memory, user filesystem, Accessibility (`CGEvent`), and—via the networkless `PestoImageDecoder.xpc`—outbound network exfiltration from local media decoding. Documentation states this boundary accurately without overclaiming.
- **Core & iOS Decode Hardening:**
  - `PerceptualHasher.pixelDigest` checks header dimensions with `multipliedReportingOverflow` before decoding pixels.
  - `ImageDownsampler.boundedImage` fails closed (`nil`) when header dimensions are missing or non-positive.
  - `ImageDownsampler.pdfThumbnailPNG` and `CollectionFilePolicy.opensAsPDF` enforce byte limits and finite, positive `cropBox` bounds.
  - iOS `ItemProviderCapture` routes image conversion through `ImageDownsampler.thumbnailPNG(from:maxPixel:)`, and `GIFFrames.decode` caps frame count at 2,000.

## Consequences
- Compromise of `URLSession`, `ImageIO`, `CoreSVG`, or `CGPDFDocument` on macOS is confined to an ephemeral App-Sandboxed XPC process with no Keychain keys, no SwiftData store, and (for local decoding) no network access.
- All macOS build, signing, benchmark, and release verification scripts must sign `Contents/XPCServices/*.xpc` with their respective entitlements before signing `Pesto.app`.
- iOS untrusted decoding remains in-process inside the iOS App Sandbox with strict pixel, byte, and frame bounds on every decode path.

## Docs affected
- `decisions/README.md`
- `docs/guide/privacy-and-security.md`
- `docs/development.md`
- `README.md`
- `AGENTS.md`
