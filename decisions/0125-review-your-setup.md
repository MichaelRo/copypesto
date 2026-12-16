# 0125. Review Your Setup, evidence from the person's own use, and longer history for new Macs

Status: Accepted

## Context
Setup offers a few choices once and then scatters them across Settings. ADR 0042 turned link previews and copies from other devices on for new installs only, so a Mac set up earlier was never offered them, and the Mac had no way back to setup at all. Some useful features also go unfound: the shelf shortcut, plain-text paste and Paste One by One.

A single "Recommended" answer does not fit every person. A work Mac that turned off copies from other devices did that on purpose. Presets and a bulk "Use Recommended" button were considered and rejected for the same reason.

## Decision
- **One list of choices, shown in two places.** `SetupReview` (Core) lists the choices for a platform. *Review Your Setup* in Settings → General shows them as a sheet. Setup's More options on the Mac, and the welcome's Two choices on iPhone and iPad, show a fixed subset (`SetupReview.setupChoices`) with no notes (ADR 0057). Setup stays three steps (ADR 0098). The menu bar switch leaves setup, because hiding the icon there could strand a new person.
- **Recommendations depend on the kind of row.**
  - *Fixed*: "Recommended: On" appears only on Launch at login and on Check for updates, and only while they are off. These answers do not depend on who you are.
  - *Evidence*: link previews, copies from other devices, backup and the shelf shortcut show no label. When the person's own numbers reach a row's threshold, they get one line instead, for example "Pesto skipped 5 copies from your other devices in the past two weeks." The line never names a device and never describes what was copied.
  - *Attention*: a missing permission, a backup that failed, or iOS refusing to add copies. Permission rows appear only while they need attention.
  - *None*: History Lock, Keep clips for, screen sharing, sync and the keyboard's Save automatically get a neutral caption.
- **Worth a look.** The sheet opens with at most three rows: attention first, then evidence by count. A row there is not repeated below it. If the sheet closes with an evidence row unchanged, that row is marked seen: it keeps its line in its own section but never returns to the top. When nothing qualifies, the sheet says "You're all set." Rows are computed once, when the sheet opens, so nothing moves while the person looks.
- **`UsageEvidence`** keeps a count per local day for the past 14 days, per device, plus the names of rows already seen, under `Setting.usageEvidence`. It holds no content, clip, app, device or time of day. It is never synced, exported or backed up. `SuggestionWipe` empties it together with the suggestion ledger on Clear History, Clear Everything, a restore and Reset Suggestions. Counting goes on while the history is locked, because a count holds nothing. While the history is locked or contents are covered, the review shows no evidence. Links copied and pinned clips are read live from the store (`StorageService.setupReviewCounts`).
- **Defaults for new installs.** A new Mac keeps clips for **90 days** instead of 30. `OnboardingDefaults.applyOnce` writes this only for a Mac that has not finished setup and only when no value is stored. The `SettingKey` default stays 30, so a Mac set up earlier keeps its 30 days. The default is only ever lengthened, because a shorter default would delete clips. Nothing else changes for new installs. Turning on update installs, a global shortcut, adding copies on open or the keyboard's Save automatically by default is refused: each either takes a key system-wide unasked (ADR 0012), downloads without being asked (ADR 0005), or reads copies without consent (ADR 0119).
- **This amends ADR 0042** for Macs set up before it. They are not switched on. The review, and later a one-time usage suggestion, shows them their own evidence instead.

## Consequences
- The Mac gains a way back to setup: the first row of General, also found by Settings search. iPhone and iPad get theirs beside Show Welcome Again.
- `SetupReviewTests` pin the rows, the notes, the cap and order of Worth a look, the seen rule and the locked rule. `UsageEvidenceTests` pin the 14-day window, the stored shape and the wipes.
- **Usage suggestions on the Mac** use the shelf's suggestion capsule as four system suggestions (`UsageSuggestionPolicy`): keep copies from other devices and show link previews, both only on a Mac that never chose (no stored value, `UsageSuggestionFacts.isNeverChosen`); the shelf shortcut, after 5 menu-bar opens on 3 days and none by shortcut; and backup, at 10 pinned clips with no backup. Each shows once ever: accepted or No Thanks, it is final. Two of them are at least 7 days apart, clip suggestions go first, and the shelf's own switch, quiet days and one-a-day limit apply. They need no Accessibility and never count toward turning suggestions off. Keep Them and Turn On change one setting and say where to change it back; the shortcut and backup suggestions open their row in Settings, so Pesto never sets a shortcut or a backup for the person. The iOS banner is recorded when it ships.

## Docs affected
- `docs/guide/settings.md`, `docs/guide/getting-started.md`, `docs/guide/privacy-and-security.md`
- `docs/feature-reference.md`, `README.md`
