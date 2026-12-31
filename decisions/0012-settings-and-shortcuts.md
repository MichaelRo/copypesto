# 0012. Settings use typed keys, row-level search and one shortcut list; onboarding and Review Your Setup guide choices from local evidence

Status: Accepted

## Context
Settings needed a coherent topic-based layout without duplicated controls, a single typed source of truth for preference
defaults, reliable global shortcut registration that cannot clash with macOS or zero key codes, and a calm onboarding
and setup-review experience across Mac and iOS that helps users discover useful settings without presets or nagging.

## Decision
**Mac Settings (`SettingsView`, ≥ 760 × 640 pt).**
- Seven topic-based panes (`SettingsSection`) in a hand-drawn sidebar (so selection uses `@Environment(\.pestoAccent)`,
  not system blue): **General, Appearance, Privacy, Shortcuts, Collections, Snippets, Data**.
- Each pane is a single grouped `Form` starting with pinned `SettingsPaneHeader`. **Data** pins a top stat strip
  (`DataStatStrip`: Clips, On disk (what Pesto's folder takes), Oldest clip; no Backup stat tile), followed by Retention, adjacent **Backup** and
  **Sync** cards (each with a switch that opens its setup sheet, honest consequence copy — "Deleting a clip on one device
  deletes it on all." / "Sync keeps the devices where you turn it on matching. It is not a backup.", warning only when
  sync is on with no backup — and folder/secrets rows), Capture rules, Found on this Mac, Import & export, Maintenance
  (including Insights), and Start Over.
- **Row-level search:** `SettingsIndex` (Core) lists every searchable row; views tag `.settingsRow("<title>")` inside
  `.settingsRowScrolling()` (`SettingsIndexDriftTests` enforces parity). Matching opens the pane, scrolls to the row
  and flashes an accent wash via `Motion.animation`.
- `ShelfKeyReference` displays fixed in-shelf keys read-only under Shortcuts.

**Typed preference keys (`SettingKey<Value>`, `Setting`).**
- Every preference has one typed `SettingKey` name and default in `Sources/Core/Runtime/Setting.swift` (and
  `Setting.allNames`, enforced by `SettingsRegistryTests`). Views use `@AppStorage(Setting.x)`, code uses
  `AppDefaults.store.value(for: Setting.x)`. AppKit strings route through `String(localized:)` (`LocalizationRoutingTests`).

**Global shortcuts (`GlobalShortcut`, Core).**
- Single source of truth for label, key/modifier `Setting` keys, default and Carbon id (ids 1–2 and 12–15; 3–11 belong
  to pinned shortcuts ⌃1–9).
- Six shortcuts: only **Open shelf** (`⇧⌘V`) and **Paste as plain text** (`⌃⌥⌘V`) start bound on fresh installs; the
  other four (paste previous, floating window, pause capture, hide clip contents) start unset.
- Modifier mask `0` = default/unset; `GlobalShortcut.disabledMarker` (`-1`) = disabled (key code `0` is `A`, never
  tested as unset). Recorder suspends live hotkeys (`GlobalHotkeySuspension`), validates against `HotkeyPolicy`, Pesto's
  own bindings and `SystemShortcuts` (macOS's active list), and Esc cancels. Double-⌘C append starts off (requires
  Accessibility).

**Onboarding (Mac & iOS) and Review Your Setup (`SetupReview`).**
- The **iOS welcome** (`Setting.welcomeShown`) is **two steps** (amended 2026-12-30, it was three), mirroring the Mac
  welcome's two-page structure while tailored for iPhone and iPad: Page 1 (*Keep what you copy*) explains Paste, Share
  and *Add Clipboard to Pesto* with Skip in the toolbar; Page 2 (*Set up Pesto*) offers a Sync invitation card above
  *Check these settings* (Keyboard & AutoFill, History Lock, inline *Load link previews* and *More Options…* for
  Universal Clipboard and clip retention), with Back in the toolbar and Done pinned at the bottom. Navigated by
  Continue/Back or horizontal swipe (`StepNavigation`, `StepSwipe`). Turning on History Lock during the welcome verifies
  biometrics/passcode and enables the lock policy without dismissing the welcome. Link-preview network loads and
  clipboard offers stay suspended while the welcome is open.
- The **Mac welcome** is **two pages** (`OnboardingProgress`; amended 2026-12-26, it was three). Page 1 says what Pesto
  does, with a demo that plays once and is then the person's to try (the shelf's own cards and
  gestures, `DemoShelf`), and asks for Accessibility; every way off it creates the encryption key, and a failure
  keeps the person there with *Try Again*; a locked keychain is explained on the page's own card (ADR 0002). Page 2 is practice: a sample is copied, picked in the real shelf and pasted into
  a field of the welcome itself (`WelcomePractice`; Pesto is in front, so there is no other app to paste into), with the
  lock, launch at login and *More Options…* below. The field shows no protected clip and is emptied when the page closes,
  the history locks or contents are covered. Closing page 2 any way counts as *Done*. The shelf shows no Accessibility bar while the welcome is open.
- **The permission companion (`PermissionCompanion`, Core; `PermissionCompanionController`).** Every "turn on
  auto-paste" goes through `AccessibilityPermission.turnOn()`: it opens the Accessibility list and shows a panel beside
  System Settings: turn on Pesto's switch, which macOS 15 and 26 list by themselves once Pesto has run, with
  Pesto's icon to drag and **+** for a list without it. The steps follow the macOS version
  (`AccessibilityPaneStyle`: from 27.3 the list is *System & App Protection Override* and is filled with **+**). The panel
  finds the window with `CGWindowList`, which needs no permission, takes the keyboard only for someone who uses keyboard navigation, VoiceOver or Switch Control,
  can be dragged, and **never clicks or types in System Settings**. It stops at *Not Now*, *Done*, when the welcome closes
  without the permission, or after ten minutes. While it can guide, macOS's own alert is not shown; a copy the list cannot keep (disk image,
  quarantined) gets that alert and no panel. The grant is noticed by asking four times a second while the panel is up, and
  no restart is offered (tried in macOS 15.7 and 26.6 virtual machines): everything that needs the permission starts on the grant. The welcome then comes forward by
  itself, except with VoiceOver or Switch Control. A permission that was on before is said to be on already, and
  `Setting.hadAccessibility` remembers it: a Mac that allowed Pesto once gets the advice for a stale row (take it out
  with **−**, add it again) at once. The list itself is closed to Pesto, so the panel claims only what it can
  observe: whether the permission is on, was on before, or was just taken back, and that something in the list changed
  (`PermissionCompanion.Stage`; `PermissionCompanionTests` walks every order of events). With no room beside System Settings the panel covers its sidebar, never the switches.
- No other permission prompt or network request fires while either welcome is open.
- **New-install defaults applied once (`OnboardingDefaults.applyOnce`, `LoginItemSetupDefault.applyOnce`):**
  - On leaving the Mac welcome's first page, *Launch Pesto at login* turns on once (real state shown, opt-out; skipped in tests;
    `Setting.loginItemOffered`).
  - On new Mac and iOS installs (never overwriting restored or existing choices), leaving step 1 for step 2 calls
    `OnboardingDefaults.applyOnce` to turn on *Link previews* and *Copies from other devices* (with captions stating
    what is sent) and set **Keep clips for** to **90 days** (`SettingKey` default stays 30 so existing installs keep
    30 days). Skipping step 1 leaves them off and marks `Setting.onboardingDefaultsOffered` so reopening *Show Welcome
    Screen* never flips them on later. History Lock starts off; Sync is offered, never started; AutoFill is an
    in-context tip on first pin/snippet (`Setting.autoFillTipShown`).
  - Never auto-enabled: auto-install updates, extra global shortcuts, iOS auto-paste on open, or keyboard Save
    automatically.
- **Review Your Setup (`SetupReview`, Core):** accessible from Settings → General (Mac) and beside *Show Welcome
  Screen* (iOS), sharing one choice list with onboarding. At most 3 "Worth a look" rows at top (attention items first,
  then
  evidence-backed rows; closing unchanged marks an evidence row seen). Fixed "Recommended: On" appears *only* for Launch
  at login and Check for updates when off; link previews, remote copies, backup and shelf shortcut use local
  `UsageEvidence` (14 days of per-day counts only under `Setting.usageEvidence` — zero content, apps or device names,
  never synced/backed up, wiped with `SuggestionWipe`, hidden while locked/covered).
- **One-time usage suggestions & habit tips:** `UsageSuggestionPolicy` (7 Mac shelf capsule suggestions, ≥ 7 days apart,
  shown once ever, with 8 s Undo on setting toggles) and `MobileHabitTips` (3 once-ever iOS library banners: *Add copies
  when Pesto opens*, the AutoFill tip, and the reminder that 100 clips or more have neither sync nor a backup saved or
  restored in the last 30 days). The reminder counts as shown only once it was on screen, never appears while the history
  is locked or covered, and its buttons open Sync and Backup; it turns nothing on by itself.
- **Two choices are a switch, not a menu, in the iOS settings (`ChoiceSwitchRow`):** both are in view, and iOS 27 adds
  Ask Siri to every menu with no way to leave it out. A yes-or-no choice is a plain toggle.

- **What a tap does on iPhone and iPad (`Setting.cardTapAction`, `CardTap`):** Open or Copy, per device and never
  exported. The key's default is Copy, so a device updated from a version that always copied keeps doing so; the first
  welcome of a new install stores Open. With Open a stray tap no longer replaces the clipboard, and each card but a
  file's carries its own Copy button. Return still copies and Space opens Details.
- **Clip Details is the one place a clip opens on iPhone and iPad.** There is no separate Preview of a card: a tap,
  Space and the menu all lead to Details, whose picture opens full screen with zoom (`ClipPreviewView`), the only way to
  read a dense screenshot. The Mac is unchanged: a click focuses, a double click pastes (ADR 0009), Space is Quick Look.

## Consequences
- Every new searchable setting needs `SettingsIndex` + `.settingsRow`; every new shortcut is a `GlobalShortcut` case.
- Existing installs keep their stored choices; new installs get 90-day retention and discoverable link previews/remote copies.
- Tests: `CardTapTests`, `CardTapUITests`, `SettingsIndexDriftTests`, `SettingsRegistryTests`, `SettingDefaultsAgreeTests`, `GlobalShortcutTests`,
  `HotkeyRecordingTests`, `OnboardingDefaultsTests`, `OnboardingProgressTests`, `PermissionCompanionTests`,
  `CompanionPlacementTests`, `WelcomePracticeTests`, `StepNavigationTests`, `SetupReviewTests`, `UsageEvidenceTests`,
  `MobileWelcomeTests`.

## Docs affected
`docs/guide/settings.md`, `docs/guide/shortcuts.md`, `docs/guide/getting-started.md`, `docs/guide/troubleshooting.md`, `docs/guide/privacy-and-security.md`,
`docs/design-language.md`, `docs/design/ios-library.md`, `docs/feature-reference.md`, `README.md`.
