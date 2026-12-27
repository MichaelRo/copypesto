# 0020. Pesto for iPhone and iPad shares one PestoCore dynamic framework from iOS 18+, captures explicitly, and matches the Mac's History Lock and covers

Status: Accepted

## Context
Pesto for iPhone and iPad brings the synced clipboard library, on-device AI, smart collections, Decode JWT and privacy
controls to mobile devices without duplicating Core logic or inflating the app bundle with five static copies of
`PestoCore` across the app and its four extensions. iOS provides no background clipboard watching and runs every target
inside the App Sandbox.

## Decision
**Single shared `PestoCore` module, dynamic iOS framework & iOS 18+ floor.**
- `Sources/Core` is one module compiling for macOS 15+ and iOS/iPadOS 18+ (`PlatformFenceTests` enforces `#if os(macOS)`
  fences on Mac-only files and prevents growth of Mac-only files in Core). `Sources/Mobile` (`PestoMobile`) imports
  `Core/` and `Shared/`, never `Features/` or `App/`.
- **One embedded dynamic framework on iOS (`PestoCoreFramework`):** `Pesto.app/Frameworks/PestoCore.framework` is
  embedded once and linked with `embed: false` by `PestoShare`, `PestoAutoFill`, `PestoKeyboard` and `PestoWidget`
  (`APPLICATION_EXTENSION_API_ONLY`, shipping its own `Sources/MobileCoreFramework/PrivacyInfo.xcprivacy`). Networking
  lives solely in `PestoCoreNetworkingLibrary`, statically linked by the app alone (`ExtensionBinaryNetworkTests`,
  `scripts/check-ios-size.sh`, `make check-mobile-size`).
- **iOS 18+ compatibility:** all targets (app, four extensions, framework, tests) inherit iOS 18.0. Liquid Glass and
  Foundation Models apply where available (iOS 26+ for AI actions, iOS 27+ for Describe Image/picture screening); iOS 18
  uses native materials and Xcode-generated fallback icons. Control Center ships `OpenPestoControl` (reads no clip) and
  `AddClipboardControl` (`AddClipboardToPestoIntent`, opens Pesto and explicitly ingests the clipboard only when
  unlocked).
- **Explicit capture & platform limits:** iOS never watches the clipboard in the background; clips enter only via
  explicit user action (Paste button, new note, Share extension, drag-drop, Shortcut, opt-in add-on-open
  `Setting.addsCopiesOnOpen` from ADR 0012, or opt-in keyboard copy saving, ADRs 0021, 0022), all through
  `StorageService.ingest`, with device-local `CaptureMethod` sealed in `ItemMetadata`
  (ADR 0002). The app's single clipboard writer is `MobileClipboard.write` (secrets `localOnly` + 120 s expiry).
  Mac-only features omitted on iOS: background watcher, global hotkeys, direct paste into other apps, Mac app importers,
  RTF snippet expansion, SVG rasterization and chunked AI summaries.

**Sync & local parity on iOS.**
- iOS is a peer sync device with its own per-install history key (ADR 0002), user-picked security-scoped sync folder
  bookmark (auto-renewed when stale, ref-counted per holder; ADR 0017), and iCloud Keychain sync key under the shared
  bundle ID (or manual recovery/words/QR pairing).
- **Mac feature parity on iOS:**
  - **Decode JWT:** same authentication gate and bounds as Mac (ADR 0003); held only in `MobileAppState.decodedJWT`,
    unselectable, cleared on lock/clear/background/cover; Copy Payload uses protected write.
  - **Copy As JSON & Markdown:** shared `StructuredPaste` with identical refusals (ADR 0009).
  - **Whole GIFs:** `SharedContentChoice` prefers GIF over still; outgoing share writes temporary `.gif` with complete
    file protection in `pesto-share` (removed on share end, lock, Clear History or launch).
  - **AI actions & Ask Pesto:** `AIActionsMenu` follows `AIAvailability.presentation` (never on secrets/covered/locked;
    bounded single-pass input); Ask Pesto sits as an **Ask** chip in search (`FallbackQueryInterpreter`), clearing on
    lock.
  - **Smart collections:** Plain/Smart editor validated by `PredicateValidator`, preserving unknown future rules.

**Settings (2026-12-27).** The iPhone shows one list. The iPad shows the same sections as pages in a sidebar
(`SettingsPage`), in a page-size sheet. The presenter picks the layout from its own size class (`SettingsSheet`),
because inside a sheet the size class describes the sheet. Whether AutoFill and the keyboard are on is read in one place
(`QuickInsertStatus`), again after a trip to iOS Settings. Pesto opens iOS Settings only when the person presses a button.

**History Lock, covers, App Switcher & outside-surfaces toggle.**
- Uses `Setting.biometricLockEnabled` (off by default) and the single `AuthenticationGrace` window (`MobileHistoryLock`).
  Locks at launch and after foreground absence past the timeout, replacing the library with a lock screen and clearing
  search text, `PreviewTextCache`, Undo, shown secrets, decoded JWTs and active sheets; pauses sync, inbox drain,
  Shortcuts and widget links. `resumePendingAnalysis` runs on boot after migrations.
- **Outside surfaces & History Lock (`Setting.showsClipsOutsideWhileLocked`, off by default):** when locked (or when
  `timeoutMinutes <= 0` upon leaving foreground), the widget snapshot carries `isLocked = true` with zero clips
  ("Locked — Open Pesto to see your clips") and the AutoFill/keyboard quick-insert set is emptied. While unlocked with a
  positive `AuthenticationGrace` timeout (`timeoutMinutes > 0`), iOS populates outside surfaces stamped with
  `expiresAt = now + graceMinutes` so widgets and the keyboard work while switching to another app and self-lock
  automatically at `expiresAt` (unlike macOS desktop widgets, which lock whenever `biometricLockEnabled` is on,
  ADR 0023). Opting into `showsClipsOutsideWhileLocked` writes them under their normal no-secret, no-locked-collection
  rules (ADRs 0003, 0022, 0023).
- **Screen-capture & App Switcher covers:** `Setting.screenSharingPrivacy` (off by default) reacts to
  `sceneCaptureState` through `ContentCover`; manual "Hide clip contents now" is non-persistent; covered iOS foot lines
  obey `CoverFacts` (age only, no app/title; ADR 0003). Each scene has a `PrivacyCoverWindow` above its sheets, made
  ahead of time in UIKit and driven by the scene's own notifications, because a SwiftUI update misses the App Switcher's
  picture. `PrivacyCover` is the rule: entering the background always covers; with the History Lock on, so does becoming
  inactive (a swipe straight to the switcher, and also Control Center or a system alert), unless Pesto itself is asking
  for Face ID or the passcode (`AuthenticationActivity`). Only becoming active uncovers, after the lock has been checked
  and, when it closed, after the lock screen has replaced the library. It draws Pesto's jar in the person's accent on
  their theme's ground (`PrivacyCoverController`), with no lock on it, because it covers with the History Lock off too.
- `EntitlementsTests` pins every iOS target's exact entitlement keys.

## Consequences
- Dynamic framework sharing shrinks the unsigned iOS archive from ~47.6 MB to ~29.0 MB with zero network symbols in
  extensions.
- Every Core change must build for both macOS 15 and iOS 18 (`make build-mobile`, `make test-mobile`).
- Tests: `PlatformFenceTests`, `EntitlementsTests`, `ExtensionBinaryNetworkTests`, `MobileSubmissionTests`,
  `MobileHistoryLockTests`, `MobileContentCoverTests`, `MobileAppStateTests`, `MobileAITests`, `AskPestoLibraryTests`,
  `SmartCollectionEditingTests`, `GIFSharingTests`, `PrivacyUITests`.

## Docs affected
`AGENTS.md` (module boundaries, Mobile paragraph), `Sources/Mobile/CLAUDE.md`, `docs/development.md`,
`docs/architecture.md`, `docs/design/ios-library.md`, `docs/guide/iphone-and-ipad.md`, `docs/testing.md`, `README.md`.
