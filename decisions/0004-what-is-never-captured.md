# 0004. Built-in exclusions are permanent, a timed allowance keeps hidden copies, and other devices' copies are controlled by one setting

Status: Accepted

## Context
Pesto never captures from password managers and keychain tools, and drops any copy carrying a concealed or transient
pasteboard marker. The built-in list is append-only so nobody removes a password manager for good and regrets it. When a
person intentionally needs to copy from a password manager briefly, managers mark every copy as concealed, so lifting
the app exclusion alone captures nothing; at the same time, password managers clear the clipboard after 10–90 seconds,
so kept copies must be strictly short-lived and masked.

Universal Clipboard puts copies from another Apple device on this Mac's pasteboard. Reading a remote copy triggers a
network transfer, so when remote copies are disabled, the watcher must drop them from markers alone before reading any
bytes.

## Decision
**Append-only built-in exclusions.** No built-in bundle ID is ever removed from `ExclusionRules.defaultExcludedBundleIDs`;
removing one needs a new ADR and reviewer approval. People may add and remove their own apps freely. Concealed and
transient markers (`ExclusionRules.concealedTypeMarkers`: `org.nspasteboard.ConcealedType`,
`org.nspasteboard.TransientType`, `com.apple.is-sensitive`, etc.) always drop a copy. Drops are counted by reason
(excluded app, concealed marker, other device) for the Privacy pane — never what was copied.

**Timed allowance (the only way past a built-in exclusion).** In Settings → Privacy → App exclusions, **Allow** offers
**15 minutes, 1 hour, 4 hours or until Pesto quits** (`ExclusionAllowances.Length`), behind authentication (ADR 0003).
End times live in `ExclusionAllowances` in memory only, never in preferences (another same-user process can write
preferences), are checked at each copy, ignore non-built-in apps, can be stopped early, and clear at launch.

**Kept allowance copies are credentials.** While an allowance runs, concealed copies from that built-in app (and only
that app; any other app's concealed copy is still dropped) are stored hidden with category `credential`, badge
"Credential", preview "Hidden by <app name>", shown only through Show (ADR 0003), never synced (ADR 0017) and never held
in Undo (ADR 0008). If the text matches a more specific secret category, that category and mask apply. Each expires when
its allowance ends and never later than 24 hours after copy (`StorageService.concealedExpiry`). Expiry, Stop or launch
removes unpinned kept copies at once (`StorageService.removeKeptConcealedCopies`).

**Copies from other devices (Universal Clipboard).**
- `Setting.keepsRemoteCopies` defaults to `false` in storage; new installs turn it on once during setup
  (`OnboardingDefaults.applyOnce`, ADR 0012) without overwriting restored or existing choices.
- A copy is remote when its types include `com.apple.is-remote-clipboard` or `com.apple.coredevice.dtpasteboardd.sync`
  (`RemoteCopyMarkers`). When disabled, `PasteboardWatcher.tick()`
  drops it from the type list alone (`dropsRemoteCopy`) before reading any bytes, preventing a Universal Clipboard
  transfer, and counts it in `PrivacyStats.remoteBlocks`.
- Remote copies ignore frontmost app exclusions (an excluded app in front does not block a phone copy, and an allowance
  cannot admit concealed remote copies); concealed and transient markers still drop them.
- Remote copies have no `sourceBundleID`, show a phone glyph, filter via the **Other Devices** chip and
  `PredicateRule.Field.isRemote`, and carry `isRemote` in backups. `PasteboardWatcher.boardHoldsUnrecordedCopy` keeps
  Quick Paste Last pointing at the right item after a dropped copy.
- Universal Clipboard files live in a macOS-protected `useractivityd` container and vanish within seconds; remote file
  copies are therefore skipped (`RemoteFileClip` reads a single picture only where the system permits it).

## Consequences
- For the duration of an allowance (at most 24 hours), a kept credential lives in history behind Show, mitigated by
  History Lock, screen-share cover and short durations.
- Removals of expired credentials are retention deletions (no sync tombstone).
- Tests: `ExclusionRulesTests`, `CredentialClipLifetimeTests`, `RemoteCopyPolicyTests`, `RemoteCopyTests`,
  `OnboardingDefaultsTests`, `ShelfActionsTests`, `OtherDevicesTests`.

## Docs affected
`AGENTS.md` (security invariants 3 and 6), `docs/guide/settings.md`, `docs/guide/privacy-and-security.md`,
`Sources/Features/Settings/ExclusionSettings.swift`, `Sources/Core/Pasteboard/CLAUDE.md`.
