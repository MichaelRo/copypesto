# 0022. AutoFill and an optional iOS keyboard read a sealed quick-insert set with sidecar thumbnails, on-device Ask, and opt-in copy saving

Status: Accepted

## Context
Inserting clips into other iOS apps requires either AutoFill's `ProvidesTextToInsert` credential provider (zero Full
Access needed) or a custom keyboard extension (`PestoKeyboard`, one Globe tap away). Both extensions run in separate
sandboxed processes under tight memory limits and must never open SwiftData, hold the history key, hold the inbox
private key or make network requests (ADRs 0002, 0005, 0011, 0021).

## Decision
**Sealed quick-insert set (`quick-insert.pestoquick`) & sidecar thumbnails (`QuickInsertThumbStore`).**
- Enabled per surface by `Setting.keyboardEnabled` and `Setting.autoFillEnabled` (migrated from legacy
  `Setting.quickInsertEnabled`; turning both off removes the set, thumbnail/GIF sidecars, keyboard additions file and
  key).
- Sealed with AES-GCM-256 (`PESTOQIS`, AAD `PESTOQIS || 0x01 || pesto.quick-insert.v1`, atomic write with
  `.completeFileProtectionUntilFirstUserAuthentication` matching its key's `AfterFirstUnlockThisDeviceOnly` class and
  its thumbnail/GIF sidecars so background sync rewrites on a locked phone never wipe the set, **3 MB** read cap) under
  a dedicated random 256-bit key (`AppIdentity.quickInsertKeyAccount`) in Keychain
  group `$(AppIdentifierPrefix)net.copypesto.pesto.quick-insert` shared only by `PestoMobile`, `PestoAutoFill` and
  `PestoKeyboard` (this-device-only, never synchronized). **This key opens only the quick-insert set, its thumbnail,
  GIF and picture sidecars, and the HKDF-derived keyboard additions file.**
- **Eligibility (`ShortcutClipSearch.isOfferedOutsidePesto`):** never secrets (including pictures whose OCR text holds
  a secret), pending clips, content-filter-flagged clips, expiring clips, `.file` clips or locked-collection clips
  (ADR 0003). Emptied on Clear History and History Lock (unless `Setting.showsClipsOutsideWhileLocked` is on, ADR 0020);
  rewritten ~1 s after store saves, on leaving foreground and after background sync exchanges.
- **Bounds (`QuickInsertPolicy`):** text-first — up to **500 recent**, **100 pinned** (also one in a
  collection, even one hidden on this device: hiding takes away its chip, and only a lock keeps its clips in),
  **100 snippets** (including
  fill-in snippets with bounded `safeFieldMemory` and interactive `KeyboardSnippetFillPage`, excluding only `clipboard`,
  `app` and `selection` system-context tokens via `TemplateExpander.fillsWithoutSystemContext`), and **12 collections ×
  60 clips** (plain/smart collection scans keep a 300-clip window), ≤ 32 KB/clip, **1 MB** text budget, **512 KB**
  titles/sources budget, up to 120 pictures with recognized text up to 8 KB each / 512 KB total (truncated to 1 KB
  rather than dropped), plus up to 12 app icons (≤ 48 KB) and source colors (`SourceAppLook`) so extension cards match
  the app (`QuickInsertCardFace`, ADR 0013).
- **Thumbnail & GIF sidecars:** each picture thumbnail (≤ 240 px, ≤ 24 KB, PNG if transparent else JPEG) lives in its
  own sealed file `quick-insert-thumbs/<clip id>.<revision>.pestothumb` (total ≤ 4 MB, same key, clip id + revision as
  AAD, `.completeFileProtectionUntilFirstUserAuthentication`, opened on demand when drawn); animated GIFs live in
  `quick-insert-gifs/<clip id>.<revision>.pestogif` (`QuickInsertGIFStore`, up to 8 GIFs, ≤ 6 MB each / 24 MB total,
  same key, AAD `quick-insert-gif:<clip id>:<revision>`, `.completeFileProtectionUntilFirstUserAuthentication`, skipping
  re-sealing unchanged revisions). All sidecar folders are removed on clear/lock/off/error.
- **Picture sidecars (`QuickInsertPictureStore`):** what the keyboard copies for a still is the picture and not its
  thumbnail, which pasted as a blurry stamp. Up to 24 pictures (12 of them the pinned ones, then the newest), ≤ 3 MB
  each and 24 MB total, live in `quick-insert-pictures/<clip id>.<revision>.pestopicture` (same key, AAD
  `quick-insert-picture:<clip id>:<revision>`, same protection class and eligibility as the set). A JPEG or PNG that fits
  keeps its pixels byte for byte and loses its metadata (place, camera, dates, a generator's prompt) and whatever
  follows its end, such as a motion photo's video (`JPEGSegments`, `PNGChunks`: only the parts that draw it are copied);
  anything else is drawn again, at 4096 px or as much smaller as 3 MB takes. They are kept only while Pesto's keyboard
  is turned on and among the person's keyboards, checked again each time Pesto opens. The app writes them last, apart
  from the set, one at a time, and stops when the set is emptied or iOS ends its time; a background refresh makes none.
  What left the set is removed before the set is written. A picture with no room leaves only its size beside the others,
  so it is not decoded again. The keyboard opens a picture only on a tap, and never decodes it.

**AutoFill text insertion (`PestoAutoFill`, `net.copypesto.pesto.autofill`).**
- `Info.plist` declares `ProvidesTextToInsert` and `ProvidesPasswords` (no passkeys or OTPs; pinned by
  `EntitlementsTests`), while `AutoFillViewController` only serves `prepareInterfaceForUserChoosingTextToInsert` and
  cancels every credential, password, passkey and OTP entry point.
- Displays searchable Pinned, Snippets and Recent text cards (`QuickInsertCardFace`), with Cancel and search in the
  toolbar and no settings button (`ExtensionRuntimeCallTests` enforces no gear/directions alert and no string-selector
  private API calls across extensions).

**Optional iOS keyboard (`PestoKeyboard`, `net.copypesto.pesto.keyboard`).**
- **Opt-in, no network, no typing into host apps:** requires Full Access to read `QuickInsertFile` (without Full Access,
  offers a numbers-and-punctuation pad meeting Guideline 4.4.1 without reading the set). Never opens SwiftData or holds
  the history/inbox-private/sync keys; `ExtensionBinaryNetworkTests` verifies zero network symbols in the extension.
- **Light and dark, text size:** once it is on screen the keyboard is drawn in the inherited trait, which is what iOS
  draws the ground and the Globe row in. `keyboardAppearance` decides only until then: iOS turns a field's "default" into
  dark or light when the field gets focus and leaves it there when the phone changes (`KeyboardAppearanceStyle`). The
  height is fixed, so text stops growing at the first accessibility size.
- **Shelf layout, sizes & cards:** **All** is newest first; chosen collection chips, round Search key, gear chip
  (opening Keyboard Settings, which opens Pesto via plain responder-chain `UIApplication.open` only on tap with Full
  Access, never a string selector), and iOS bottom row. Three sizes (`Small`, **`System`** default matching iOS keyboard
  height, `Large`; legacy `medium` decodes as `.system`).
- **Pictures & screen capture:** a picture's card and search pill carry a `doc.on.doc` mark, because a tap can only
  copy it; the whole card is the target, and no other extension's card has the mark. Tapping an animated GIF card copies its full sealed GIF from `QuickInsertGIFStore`
  (≤ 6 MB) to `UIPasteboard.general`, and a still copies its picture from `QuickInsertPictureStore`
  (`localOnly: true`, 120 s expiry, `"Copied, paste it"`). A picture that is not kept (beyond the 24 or the
  24 MB, or saved by the keyboard since Pesto was last open) copies its thumbnail and says so:
  `"Small copy. Open Pesto for the original."` Pictures with secret-scanned OCR text offer a `text.viewfinder` badge / long-press **Insert
  Text** / VoiceOver action inserting the text. Active `sceneCaptureState` covers the keyboard strip (ADR 0020).
- **On-device search & Ask in Pesto's own field:** letter keys type **only** into Pesto's own search field (never into
  the host app), keeping the shelf's exact height (`KeyboardSearchLayout`), supporting the person's active keyboard
  languages (`SearchKeyboardLayout`, `HangulComposer`, language key `"EN"`/`"HE"` beside `123`). Pressing **Done**
  returns to the shelf showing matches under a removable term chip until cleared or hidden.
  - **Ask (`KeyboardAsk`, `FallbackQueryInterpreter`):** an **Ask** control leads the search page matches (Done stays
    Done). Sends **only** the ≤ 64-char question typed in Pesto's field to Apple's on-device model (when
    `QuickInsertSet.asksWithModel` is on and available; otherwise `RuleBasedQueryInterpreter`) and applies returned
    `AskPestoQuery` filters locally to the quick-insert set (never sending clip content; no semantic vectors in the
    keyboard). Cancels on edit/close/hide with generation guards.
- **Saving copies & selected text:**
  - **Save Selection:** when text is selected in the host app (never touching the clipboard, ≤ 2 MB), a *Save Selection*
    chip seals it into the app-group HPKE inbox (ADR 0021). The keyboard never reads text before/after the caret.
  - **Save copies (`Setting.keyboardCapture`):** **Off** (default) or **Automatically** (legacy `"button"` decodes as
    `off`; no `UIPasteControl` button). In `Automatically` mode with Full Access, `KeyboardClipboardCapture` checks
    `changeCount` every 0.5 s while visible, skips concealed/transient/disallowed remote copies (`RemoteCopyMarkers`),
    seals new copies (text ≤ 2 MB, pictures ≤ 8 MB / 2,048 px) into the HPKE inbox (version 3 format carrying clipboard
    and remote flags, ADR 0021). Non-secret text additions display newest-first from `keyboard-additions.pestoquick`
    (≤ 24 clips / 1 MB, AES-GCM under `HKDF-SHA256(quickInsertKey, info: "pesto.keyboard-additions.v1")`, deleted by the
    app on Clear History, History Lock or turning off; never read by the app). Copied pictures seal to the HPKE inbox
    only (showing `"Saved to Pesto"`) and are never written unscreened into `keyboard-additions.pestoquick`; they appear
    in Quick Insert once Pesto drains the inbox and runs OCR secret and content-filter screening (ADRs 0003, 0006).

## Consequences
- Compromise of AutoFill or the keyboard yields at most the non-secret quick-insert set and sidecars, never the history
  key, secrets, locked collections or full store.
- Turning on Full Access shows Apple's standard system alert; AutoFill remains available for users who prefer zero Full
  Access.
- Tests: `QuickInsertEnvelopeTests`, `QuickInsertSelectionTests`, `QuickInsertCapacityTests`,
  `QuickInsertEncodedSizeTests`, `QuickInsertCollectionsTests`, `KeyboardMenuTests`, `KeyboardSearchTests`,
  `KeyboardSearchMetricsTests`, `KeyboardCaptureTests`, `KeyboardAdditionsTests`, `KeyboardSelectionTests`,
  `KeyboardSizeStoreTests`, `KeyboardRenderingTests`, `ExtensionRuntimeCallTests`, `ExtensionBinaryNetworkTests`,
  `EntitlementsTests`.

## Docs affected
`AGENTS.md` (security invariants 1, 2; Mobile paragraph), `Sources/Mobile/CLAUDE.md`, `docs/design/ios-keyboard.md`,
`docs/design/ios-library.md`, `docs/guide/iphone-and-ipad.md`, `docs/guide/privacy-and-security.md`, `docs/app-store-ios.md`,
`docs/testing.md`.
