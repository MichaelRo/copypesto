# 0023. Recent Clips and Lock Screen widgets read only a sealed per-extension snapshot, kept only while installed, with Mac widgets gated on dual provisioning profiles

Status: Accepted

## Context
Home Screen, desktop, Notification Center and Lock Screen widgets run in separate sandboxed WidgetKit extension
processes (`PestoWidget` on iOS, `PestoControls` on Mac) when Pesto itself is not running. Giving a widget process the
per-install history key or SwiftData store would violate the single-process store and key-isolation invariants
(ADRs 0002, 0011). On macOS, a Developer ID app cannot share an App Group container or Data Protection Keychain group
with a sandboxed extension without embedded provisioning profiles authorizing both entitlements.

## Decision
**Sealed widget snapshot (`widget-snapshot.pestowidget`, `SealedGroupFile`, `WidgetSnapshotSelection`).**
- Stored in `group.net.copypesto.pesto`, encrypted with AES-GCM-256 (`PESTOWGT`, AAD `PESTOWGT || 0x01 || pesto.widget-snapshot.v1`,
  atomic write with `.completeFileProtectionUntilFirstUserAuthentication` matching its `AfterFirstUnlockThisDeviceOnly`
  key so Lock Screen timelines and background refreshes succeed while the device is locked, **1.5 MB** read cap) under a
  dedicated random 256-bit key
  (`AppIdentity.widgetKeyAccount`) in a dedicated Keychain access group (`$(AppIdentifierPrefix)net.copypesto.pesto.widget`,
  this-device-only, never synchronized). Only the main app and the widget extension hold that Keychain group; AutoFill
  and the keyboard cannot read it, and the widget cannot read theirs or the history key. When a timeline read fails on an
  existing file, both providers schedule a 15-minute retry (`.after`) instead of `.never`.
- **Existence lifecycle:** on macOS, kept only while `Setting.widgetsEnabled` is on and at least one Pesto widget is
  installed (`WidgetCenter.currentConfigurations`). On iOS, kept proactively whenever `Setting.widgetsEnabled` is on and
  unlocked (`writesProactively: true`) so freshly added Home Screen and Lock Screen widgets render immediately without
  requiring an extra trip back into Pesto (and `WidgetTarget.isInstalled` returns `Bool?` so transient WidgetKit errors
  never drop the snapshot). Whenever `Setting.widgetsEnabled` is turned off (`WidgetSnapshotGate.disabled`), both file
  and key are removed immediately. Rewritten ~1 s after store saves (one write at a time) and immediately on Clear
  History / Clear Everything / lock / cover changes.
- **Contents (strictly `ShortcutClipSearch.isOfferedOutsidePesto`):** never secrets, pending clips, content-filter-flagged
  clips, expiring clips or locked-collection clips (ADR 0003). Carries:
  - newest 8 recent clips and 6 pinned clips, also those in a collection;
  - up to **24 collections** (`sortOrder`: name, symbol, color, smart flag — never rules), each with up to 8 clips
    (plain collections scan their newest **60** members in `CollectionOrder.sorted`; smart collections scan newest 300);
  - per clip: id, kind, 200-char preview, whole text ≤ 4 KB (32 KB total) for text/code/link/color, link host/path
    (no query/fragment), color hex, source label, date, pin flag, picture signals and thumbnails ≤ 240 px / 24 KB
    (PNG for transparent pictures, JPEG otherwise; 160 KB total), plus up to 24 app icons (≤ 96 KB) and theme ground/card
    colors (ADRs 0013, 0015). Never notes, tags, user titles, file folders or full images.
- **Lock, disable & cover states (`WidgetSnapshotGate`):**
  - `Setting.widgetsEnabled` off: `.disabled` removes the snapshot file and key.
  - History Lock on (Mac always locks whenever `biometricLockEnabled` is on; iOS locks while locked or when
    `timeoutMinutes <= 0` on leaving foreground, and stamps `expiresAt` during a positive unlocked `AuthenticationGrace`
    window unless `Setting.showsClipsOutsideWhileLocked` is on, ADR 0020): writes a `WidgetSnapshot.locked` snapshot with
    zero clips ("Locked — Open Pesto to see your clips").
  - Mac Clip Contents hidden / screen-share cover active: writes a `WidgetSnapshot.hidden` snapshot with zero clips
    ("Clip contents hidden").

**Home Screen & Mac desktop widget (`RecentClipsWidget`, shared `Sources/Widget`).**
- **Card-shaped grids & paging (`WidgetSize.grid`, `WidgetPaging`):** Small 1 card, Medium 1×2, Large 2×2, Extra Large
  (iPad only) 2×4 (halved at accessibility text sizes). Medium and Large page via `ShowClipPageIntent`, storing page
  state solely in the extension's own preferences (`Setting.widgetPages`) and resetting on a new snapshot or after 10 min.
- **Actions (`WidgetTap`):** **Copy** (default), **Open in Pesto** (`pesto://clip/<UUID>/show`), **Open the Clip**
  (`…/open`, `http`/`https` only). On iOS, Copy runs `CopyClipIntent` in-place for whole texts ≤ 4 KB (larger clips and
  pictures open Pesto via `pesto://clip/<UUID>`). On Mac, every tile uses a `Link` / `.widgetURL` through
  `AutomationURLHandler` → `AppState.writeItem` so no pasteboard write bypasses the Mac's write gate or lock check.
  `WidgetLink` strictly validates scheme, host `clip`, UUID and action with no query/fragment; the app re-checks
  eligibility before acting.

**iOS Lock Screen accessory widgets (`LockScreenClipsWidget`, `AppIdentity.lockScreenWidgetKind`).**
- Separate iOS-only widget (`accessoryCircular`, `accessoryRectangular`, `accessoryInline`) reading the same sealed
  snapshot, keeping Home Screen and Mac widget configurations clean.
- Uses iOS's native `.privacySensitive()` redaction (rendering generic redacted/placeholder content with zero clip
  metadata in VoiceOver or URLs when redacted; legacy `showsClipsOnLockScreen` intent parameter kept in schema only for
  installed widgets, omitted from UI and ignored).
- Navigates exclusively via `.widgetURL` so iOS requires unlock before launching Pesto.

**Mac widget signing gate (`PestoControls`, `MacWidgetTarget`, `WidgetSharing.current`).**
- Compiled into `PestoControls` **only** in releases built with both `SYNC_PROFILE` and `WIDGET_PROFILE`
  (`PESTO_MAC_WIDGET`, `PESTO_CONTROLS_MIN_MACOS=15.0`, `PestoSyncWidget.entitlements` +
  `PestoControlsWidget.entitlements`, verified by `scripts/check-widget-signing.sh`).
- Every other Mac build (`make run`, tests, `SYNC_PROFILE`-only releases) omits the widget completely, keeps
  `AppPaths.sharedGroupDirectory == nil` (preventing macOS 15 group-container prompts), and never touches the widget
  Keychain group. `WidgetSharing.current` checks the app's own `SecTaskCopyValueForEntitlement` at runtime.

**Clear and Tinted Home Screens, and the Mac's dimmed desktop.**
- These modes keep only how opaque a thing is, so a filled card is one solid block with its text lost in it. When
  `widgetRenderingMode` is not `.fullColor` a card is a faint fill with an outline, a color clip shows its hex and no
  swatch, and a picture stands inside the card above its foot line: in its own colors on a Home Screen, and without
  color on the Mac's dimmed desktop, where macOS takes the color out of every widget.

## Consequences
- Compromise of a widget process yields at most the newest non-secret previews in the 1.5 MB snapshot, never the history
  key, secrets, locked collections or full store.
- Plain collections on widgets consider only their newest 60 members (bounding rewrite cost to ~69 ms for 24 collections);
  the keyboard keeps its 300-member window (ADR 0022).
- Tests: `WidgetSnapshotSelectionTests`, `WidgetSnapshotPerformanceTests`, `WidgetContentTests`, `WidgetLinkTests`,
  `WidgetExtensionReachTests`, `WidgetPagingTests`, `LockScreenWidgetTests`, `EntitlementsTests`,
  `scripts/check-widget-signing.sh`.

## Docs affected
`AGENTS.md` (security invariant 2, Module boundaries), `docs/release.md`, `docs/testing.md`,
`docs/guide/privacy-and-security.md`, `docs/guide/automation.md`, `docs/design/ios-library.md`, `README.md`.
