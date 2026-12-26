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
- Both Mac setup and iOS welcome (`Setting.welcomeShown`) are **three steps**, navigated by buttons, reached page dots
  (adjustable VoiceOver control) and horizontal swipe on iOS (`StepNavigation`, `StepSwipe`; jumping ahead of the
  furthest reached step is refused so permissions/choices are not skipped). No permission prompts or network requests
  fire while the welcome is open.
- **New-install defaults applied once (`OnboardingDefaults.applyOnce`, `LoginItemSetupDefault.applyOnce`):**
  - On Mac setup's last step, *Launch Pesto at login* turns on once (real state shown, opt-out; skipped in tests;
    `Setting.loginItemOffered`).
  - On new Mac installs (never overwriting restored or existing choices), setup turns on *Link previews* and *Copies
    from other devices* inside "More options" (with captions stating what is sent) and sets **Keep clips for** to
    **90 days** (`SettingKey` default stays 30 so existing Macs keep 30 days). On iOS, link previews turn on only when
    step 2 appears (skipped welcome leaves them off); History Lock starts off; Sync is offered, never started; AutoFill
    is an in-context tip on first pin/snippet (`Setting.autoFillTipShown`).
  - Never auto-enabled: auto-install updates, extra global shortcuts, iOS auto-paste on open, or keyboard Save
    automatically.
- **Review Your Setup (`SetupReview`, Core):** accessible from Settings → General (Mac) and beside Show Welcome Again
  (iOS), sharing one choice list with onboarding. At most 3 "Worth a look" rows at top (attention items first, then
  evidence-backed rows; closing unchanged marks an evidence row seen). Fixed "Recommended: On" appears *only* for Launch
  at login and Check for updates when off; link previews, remote copies, backup and shelf shortcut use local
  `UsageEvidence` (14 days of per-day counts only under `Setting.usageEvidence` — zero content, apps or device names,
  never synced/backed up, wiped with `SuggestionWipe`, hidden while locked/covered).
- **One-time usage suggestions & habit tips:** `UsageSuggestionPolicy` (7 Mac shelf capsule suggestions, ≥ 7 days apart,
  shown once ever, with 8 s Undo on setting toggles) and `MobileHabitTips` (2 once-ever iOS library banners: *Add copies
  when Pesto opens* and the AutoFill tip).

## Consequences
- Every new searchable setting needs `SettingsIndex` + `.settingsRow`; every new shortcut is a `GlobalShortcut` case.
- Existing installs keep their stored choices; new Macs get 90-day retention and discoverable link previews/remote copies.
- Tests: `SettingsIndexDriftTests`, `SettingsRegistryTests`, `SettingDefaultsAgreeTests`, `GlobalShortcutTests`,
  `HotkeyRecordingTests`, `OnboardingDefaultsTests`, `StepNavigationTests`, `SetupReviewTests`, `UsageEvidenceTests`,
  `MobileWelcomeTests`.

## Docs affected
`docs/guide/settings.md`, `docs/guide/shortcuts.md`, `docs/guide/getting-started.md`, `docs/guide/privacy-and-security.md`,
`docs/design-language.md`, `docs/design/ios-library.md`, `docs/feature-reference.md`, `README.md`.
