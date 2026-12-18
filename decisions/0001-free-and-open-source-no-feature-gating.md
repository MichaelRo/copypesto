# 0001. Pesto is free and open source, every feature ships on every install, it installs as one copy in Applications, and it ships in English until native-reviewed

Status: Accepted

## Context
A paywall in front of the features that make a clipboard manager useful works against the goal of a tool anyone can
rely on; the product is meant to win on craft rather than scarcity. The code is published under the MIT license, the Mac
app is distributed from its own website (not the Mac App Store), and the iPhone and iPad companion app is free on the
App Store (ADR 0020).

Pesto also needs exactly one installed copy on the Mac. Launch at login registers only an app in an Applications folder,
updates replace the app in place, and the Accessibility grant belongs to the copy that asked for it. People who run an
app from a disk image or the Downloads folder rarely move it.

Separately, shipping unreviewed machine translations degrades clarity on security and privacy controls; every shipped
language must be reviewed by a native speaker.

## Decision
**No gating.**
- Every feature is available on every install: no history cap, no collection cap, no gate on sync, AI actions, insights,
  the History Lock or the content filter. There is no feature-flag, tier or gate code, and no StoreKit.
- Support is voluntary and outside the app: a plain link to the project's GitHub Sponsors page (`.github/FUNDING.yml`,
  the README). No badge, icon, theme, credit or capability inside Pesto depends on having donated, and the app never
  nags. A link in About is one quiet line.
- Pesto never handles payment: no payment form, card field or checkout in the app.
- A paid tier of any kind needs a new decision record.

**One installed copy on Mac.**
- The release disk image (`scripts/make-dmg.sh`) shows Pesto, an arrow and an Applications shortcut over a background
  that says "Drag Pesto into Applications" (`scripts/make-dmg-background.swift`). Finder lays the window out, so the
  script needs a logged-in session. `make dmg-preview` builds an unsigned copy to look at.
- On a normal launch from anywhere other than an Applications folder, Pesto asks once per launch whether to move itself
  (`InstallLocation.evaluate`, `AppDelegate.offerToMoveToApplicationsIfNeeded`). Accepting runs `AppInstaller`: it
  copies the app to `/Applications` (or `~/Applications` when that is not writable), moves an older copy there to the
  Trash, opens the new copy and quits; from a disk image it also ejects the image shortly after. "Don't ask again" is
  remembered (`Setting.installPromptSuppressed`).
- A copy run from `.build`, `DerivedData` or `Build/Products` is never asked: development builds run in place on
  purpose. The prompt requires `LaunchMode.usesSystemIntegrations`, so a UI-test or hosted-test launch never shows it.
- If the copy fails, an alert tells the person to drag the app into Applications themselves.

**Companion app discovery.**
- `AppAnnouncement.iPhoneLaunch` (id `ios-launch`) announces Pesto for iPhone and iPad once on the Mac shelf banner once
  the history holds at least 30 clips, after onboarding, never in a UI test or while the History Lock is on
  (`AnnouncementPolicy`). Dismissed, opened or finished, it never returns (`Setting.dismissedAnnouncementIDs`).
- *Get Pesto for iPhone* opens a popover with a locally drawn Basil QR code (`CompanionQRCode`, `QRMatrix`, dark on
  light in both appearances, error correction H), *Open App Store* and *Done*. Each app links to the other through
  `CompanionApps` (Mac About and Settings → Data → Sync; iOS Settings → Support and Sync when off). `apps.apple.com` is
  a user-opened host in `NetworkGuardTests` (ADR 0005).

**English-only until native-reviewed.**
- Every surface ships in English only (macOS, iOS/iPadOS and extensions, App Store metadata, website) until a native
  speaker reviews a language and a new ADR restores it.
- `scripts/park-locales.py` moves non-English strings into `localization/parked/<Catalog>.xcstrings` outside every
  target (`--restore` merges them back byte for byte). `LocalizationRoutingTests` fails if a live catalog holds any
  language other than `en` or if a parked key no longer exists in the live catalog.
- `scripts/upload-app-store-metadata.mjs` uploads only `ASC_LOCALES` (default `en-US`).

## Consequences
- No revenue mechanism ships; adoption and quality are the goals.
- A quarantined app launched from Downloads runs from a translocated read-only path; copying from it works, so the move
  needs no knowledge of the original folder. Replacing a running copy in Applications trashes it until it quits.
- Every build shows English regardless of device language; catalogs stay small and new strings need no translation until
  a language is restored through a native pass.
- The App Store id is compiled in (`CompanionApps`); a new listing means a new release.
- Tests: `InstallLocationTests`, `LocalizationRoutingTests`, `AppAnnouncementTests`, `CompanionQRCodeTests`,
  `AnnouncementSnapshotTests`, `NetworkGuardTests`.

## Docs affected
`README.md`, `.github/FUNDING.yml`, `docs/development.md`, `docs/copy-guide.md`, `docs/app-store-ios.md`,
`docs/app-store-localizations.md`, `docs/feature-reference.md`, `docs/guide/settings.md`, `AGENTS.md` ("No feature gating", security invariant 1).
