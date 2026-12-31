# 0003. Secrets are masked and shown on request, one authentication window guards protected actions, covers leak nothing, and Strict filtering admits only verified content

Status: Accepted

## Context
People copy card numbers, API keys, tokens and passwords outside password managers, and the shelf or library displays
cards anyone near the screen can read. Refusing to store them would break the tool; showing them at rest or through
side doors (hover, Quick Look, drag, AI, extensions) would leak them. Separately, people need per-collection locks for
sensitive groups, local sensitivity rules that adapt to false positives without weakening hard secret matchers, Strict
admission for explicit media and flagged links, and a screen-share cover that works even though `NSWindow.sharingType = .none`
stopped working against ScreenCaptureKit on macOS 15.4.

## Decision
**Secret detection and masking.** `SensitiveContentDetector` runs at ingest on clip text and on the full recognized text
of pictures (`detectAnywhere`, up to 100,000 bytes for OCR and up to `ClipSizePolicy.maxTextBytes` / 10 MB for text in
50,000-byte whole-line windows, splitting oversized lines into 10,000-character pieces). For pictures, `detectAnywhere`
also joins consecutive all-digit tokens across line breaks matching printed card groupings (`4-4-4-4`, `4-6-4`,
`4-6-5`, `4-4-4-4-3`) with 13–19 digits, Luhn and issuer prefix checks. Categories (`SensitivityCategory`): `credit_card`,
`ssn`, `jwt`, `api_key`, `oauth_token`, `private_key`, `password`, `marked_secret` and `credential` (kept allowance copy,
ADR 0004). No separate Password clip type exists; passwords are text masked with Treat as Secret. A hit stores the
category and `sensitivityMaskedPreview` while the real payload stays sealed (ADR 0002); a picture holding a secret
keeps no recognized-text file and uses the secret cover (lock, mask, "Picture", category badge), never the
no-authentication content-filter blur. A lint rule keeps `Features/Grid` from reading `previewText`.

**Covered cards offer no side door.** `CardConcealment` covers masked secrets (not shown), content-filter blurs,
pending-analysis clips and screen-share / Hide Clip Contents covers, switching off hover cards, Quick Look, AI actions
and file-writing drags. Masked secrets and blurred sensitive cards may still be dragged inside the shelf or in memory
with zero cleartext temp files (`offersFileRepresentation == false` for secrets). `CardConcealment.allowsFootGlow` is
`!screenShareBlur && !nsfwBlurred && !pendingAnalysis`: masked secret text cards keep their source-app foot glow
(ADR 0013), while secret pictures, NSFW blurs, screen-share covers and pending clips omit it.

**Paste never shows; Show and Decode JWT are gated.** Return, ⌘1–9 and double-click paste a covered card directly
(writing the real payload protected: concealed and `.currentHostOnly` on Mac; `localOnly` with 120 s expiry on iOS).
- **Show** asks for authentication (`AuthenticationGrace`), then reveals up to 500 characters in place — or draws the
  picture in place for a secret picture (`HiddenClipReveal.revealed(type:payload:)`) — until Hide, shelf/window close,
  card off-screen, History Lock or cover (`hideSecretsGeneration`, no timer). Content-filter blurs (not secrets) reveal
  without authentication. On a card of a selection every way in (the button, the cover, the menu, ⌘E, VoiceOver) shows or
  hides the whole selection, after one authentication, and never a clip that is not on the shelf (`ShelfBulk`).
- **Decode JWT** (`JWTDecoder`, Core/Paste) is a second way into a JWT secret behind the same Show authentication gate:
  disabled when covered or when authentication is unavailable, read-only in view state (never stored, logged or sent to
  AI), closes with Show, never displays the signature, states it is unverified (and flags `alg: none`), enforces 16 KB
  input / 64 KB part bounds, and copies payload via protected write.

**One authentication window (`AuthenticationGrace`).** One setting ("Ask for Touch ID again after": 1, 5, 15 or 60
minutes, default 5) governs both the grace window and the History Lock idle timeout. Held in memory; cleared on lock,
sleep or wake.
- Always authenticates when active: unlocking an active History Lock (`HistoryLockPolicy.unlock`, which starts a new
  grace window; the setting also governs the idle lock timeout).
- Uses grace window: Show, Decode JWT, opening a locked collection, Show on a learned text rule, and Allow for a
  built-in excluded app (ADR 0004).
- `ProtectedAction` (backup, restore, export, import) asks only while History Lock is on.
- Always asks fresh (`requireFresh`): turning History Lock off, showing recovery keys (ADRs 0010, 0017), Clear Everything.
- A locked history opens only with an unlock or by switching the lock off. A longer timeout chosen meanwhile does not
  open it, and locking ends the grace window.
- While locked, a person's change is refused, not only hidden: `ClipEditor` and `CollectionStore` take the lock with no
  default and report `HistoryLockedError`, which also brings up the lock where the person is; views use
  `unlockedStorage` (nil while locked). What waits for an answer (the export panel, the Clear question, a snippet's
  values) checks again after it. A setting that deletes clips (retention, clear on quit or on screen lock) is written
  through `Binding.afterUnlock`, and learned rules sit behind `HistoryLockGate`.
- Nothing turns sync on, resets it or gives another device the sync key (`SyncController.refusesWhileLocked`), and a
  recovery key on screen goes away with the lock. Sync pauses while locked. Capture, analysis and expiry go on behind
  the lock, so `StorageService` itself is not guarded.
- On Mac, authentication draws inside the shelf (`LAAuthenticationView`, `BiometricLockOverlay`) so the shelf stays open.
  If a Mac cannot authenticate (`AuthenticationAvailability`), protected reads fail closed (Show, Decode JWT, Recovery Key,
  Allow refused; History Lock cannot turn on; Clear Everything keeps confirmation).

**Screen-share cover & zero-leak covered face.** `ScreenShareDetector` (permission-free heuristic when
`Setting.screenSharingPrivacy` is on, off by default) checks every 3 s for mirrored displays, sharing/recording apps, or
`BrowserShareSignature` via `CGWindowListCopyWindowInfo` (owner, layer, bounds; never titles). **Hide Clip Contents**
covers manually (menu, Shortcuts, Focus filter, optional global shortcut; not persisted). `ContentCover` is the one rule.
- A picture held at an angle is read level: `TextRowStraightener` turns the text rows by their median angle before they
  are joined (2° to 45°), and the literal second pass reads the whole picture turned level. When only the rows as they
  lie show a secret, that reading is kept.
- `ShareCover` decides how long a sign of a share counts. A browser's bar can be hidden while the share goes on, so once
  seen it counts until that browser process quits. A mirrored display or a sharing app counts while it is there. The
  detector also looks at once when the shelf, the quick menu or the floating window opens.
- The person can say the share ended: **Show Clip Contents** in the menu bar, on the covered shelf (the `shareCover`
  capsule) and in Settings. A browser's bar ended that way covers again once it has gone away and come back. An open app
  or a mirrored display looks the same before and during a share, so for those Show ends when the shelf closes and
  after 5 minutes at the latest. Any other sign still covers. The global shortcut, the Shortcuts action and a Focus filter lift only a cover made by hand: pressed blind or
  run by themselves, they could uncover the clips in the middle of a share.
- A cover also closes Quick Look, and covers the AI answer panel, the recent searches and the clips in Settings (Snippets
  and pinned clip shortcuts), puts away a learned rule's shown text, closes an open note and leaves remembered answers
  out of a snippet's prompt. Collection names stay, as on the shelf.
- `CoverFacts` (Core) is the sole input to `CoveredCardFace` and VoiceOver on covered cards: only the ⌘ number (1–9),
  kind as one plain word (`Text`, `Link`, `Image`, `File`, `Color`, `Code`; any secret reads `Text`), relative age, and
  optional user color mark (`mark: ClipMark?`).
  Never app name/tile, sensitivity category, size, title, file name, link host, color hex/tint or thumbnail. On iOS,
  `ItemFootLineView(covered:)` shows age only.
- Screen-share covered context menus offer only `CardMenuItem.coveredAllowed` (Paste, Paste as Plain Text, Copy, Delete;
  verified by `CoveredMenuWiringTests`) plus Show wired separately. Content-filter blurs keep full management menus.
- On iPhone and iPad a Show belongs to the text it was asked for (`SecretReveal` keeps the content hash), so text that a
  sync or an edit puts into a shown secret is hidden, also while no card of it is on screen. Clip Details
  hides an unshown secret's note, as the Mac's clip window does, in the same words whether or not it has one.

**Locked collections (per device).** `Setting.lockedCollections` stores locked plain-collection ids on this device only
(never synced or backed up; smart collections cannot be locked). `CollectionLock` enforces:
- Inside Pesto, clips in a locked collection appear only on its own chip after authentication — never in All, Pinned,
  global/semantic search or smart collections.
- Outside Pesto, every `ShortcutClipSearch` entry takes the locked set with no default: Shortcuts, AppleScript, widget
  links, widget snapshots, keyboard/AutoFill quick-insert sets and `last-item.json` exclude them, opened or not.
  `AppState.writeItem` refuses clips in unopened locked collections.
- Unlocking, deleting or exporting a locked collection asks for authentication. Lock state closes with shelf/background/lock/sleep.

**Strict content filtering (Mac and iOS).** Show, Blur (default) and Hide control display; **Strict** combines verified
on-device admission with hiding previously flagged clips (leaving existing history intact):
- New pictures and GIFs require a positive on-device screening verdict (including bounded frame checks) before storage;
  when the model is unavailable, Strict skips new pictures and GIFs.
- New local Link clips, imports, edits and incoming sync links are refused if the local URL detector flags the address
  (zero network requests; unknown links remain eligible; previously flagged links never fetch previews under Strict).
- Incoming sync refusals advance the journal without emitting peer deletions. Backup restore and secret masking retain
  their existing behavior. Search never reveals flagged clips while Strict is on.

**Personal & learned sensitivity rules (device-local, asymmetric).**
- **Treat as Secret** (text, code, and pictures → `markedSecret`, purging recognized-text files, thumbnails, barcodes
  and sidecars) and **Not a Secret** (behind authentication; heuristic matches `api_key`, `password`, `markedSecret`
  unmask directly and may teach a local `notSecretValue` rule, while hard matchers — credit cards, private keys, JWTs,
  vendor-prefixed tokens, SSNs, bcrypt/argon2 hashes — require an explicit warning confirmation + authentication and
  unmask only that clip and its exact twins via `shownByChoice`, never relaxing global hard matchers for future copies;
  temporary password-manager `credential` copies remain excluded).
- **Mark as Sensitive** is offered on every clip type via `ItemMetadata.alwaysCovered` (sealed, device-local), covering
  the clip in every filter mode (`ClipboardItem.isCoveredByContentFilter(in:)`).
- **Always Cover Clips from *App*** (`coverApp(bundleID)`) is taught only by that explicit menu command or Settings →
  Add Rule (`LearnedRuleTeachersTests`), never inferred, runs after admission (never drops copies), and covers local
  copies from that app in every filter mode.
- When "Learn from my choices" is on (default), choices teach up to 500 rules in `learned-sensitivity.sealed` (ADR 0002):
  site rules (`coverHost`, `showHost` — never overriding the built-in blocklist), text rules keyed only by keyed
  `contentHash` (never storing clip text; Settings → Show uses `LearnedRulePeek` after authentication to peek from live
  history up to 500 chars, ignoring locked collections), and `coverApp`. Only user actions teach (never sync, restore,
  Undo, Shortcuts or AppleScript); undoing a choice forgets the rule it taught. Past 500 rules, show-rules evict first,
  then hide-rules, with `coverApp` rules evicted last.
- **Sync tighten-only invariant (ADR 0017):** a clip's `SyncCuration.sensitivity` travels when secrets sync (never
  `credential`; receiver adopts stricter category and maps unknown categories to `markedSecret`). Local
  `ItemMetadata.shownByChoice` outlasts remote updates only for heuristic categories. Sync never uncovers a clip the
  person covered (`alwaysCovered`) and never syncs learned text/show rules; any future settings sync may only tighten
  privacy, never loosen it.

## Consequences
- False positives occur; the cost is a masked card that still pastes cleanly and can be relaxed per exact text for
  heuristics.
- Unattended unlocked devices can reveal secrets within the grace window; 1 minute is the shortest option.
- Screen-share detection cannot see single Chrome tab shares or Safari; Settings points to Hide Clip Contents. A browser
  share that ended keeps the clips covered until the browser quits or the person chooses Show Clip Contents.
- Tests: `SensitiveContentDetectorTests`, `CardConcealmentTests`, `HiddenClipRevealTests`, `AuthenticationGraceTests`,
  `AuthenticationAvailabilityTests`, `ContentCoverTests`, `CoverFactsTests`, `CoveredMenuWiringTests`,
  `JWTDecoderTests`, `CollectionLockIntegrationTests`, `LearnedRulePeekTests`, `LearnedRuleTeachersTests`,
  `LockedHistoryEditTests`, `SyncLockedHistoryTests`, `HistoryLockGateTests`, `SecretPictureRevealTests`, `SecretPictureUITests`, `StrictContentFilteringTests`.

## Docs affected
`AGENTS.md` (security invariants 2, 4, covered-card & locked-collection pitfalls), `docs/guide/privacy-and-security.md`,
`docs/guide/settings.md`, `docs/guide/using-pesto.md`, `Sources/Core/Pasteboard/CLAUDE.md`,
`Sources/Core/Storage/CLAUDE.md`, `Sources/Features/Overlay/CLAUDE.md`.
