# 0106. The iPhone app is announced once on the Mac, and each app links to the other

Status: Accepted (owner, 2026-12-03: "Mac only", "once per person", "an App Store button and a QR code", `apps.apple.com` allowed)

Amends ADR 0005's list of hosts a person may open.

## Context
Pesto for iPhone and iPad is on the App Store, and a Mac person has no way to learn that from the app. The announcement catalog (`AppAnnouncement.catalog`) has been empty since it was built. The Mac has no camera link to a phone, so a plain App Store button opens the listing on the wrong device.

## Decision
- **One announcement, Mac only, once.** `AppAnnouncement.iPhoneLaunch` (id `ios-launch`) shows on the shelf's banner when the history holds at least 30 clips, after onboarding, never in a UI test or while the History Lock is on (the rules `AnnouncementPolicy` already has). Dismissed, opened or finished, it never returns (`Setting.dismissedAnnouncementIDs`). No time limit: a person who opens the shelf a year later still sees it once.
- **A QR code beside the button.** *Get Pesto for iPhone* opens a popover on the banner with a QR code of the App Store link, *Open App Store* and *Done*. The code is drawn on the Mac in Pesto's colors (`CompanionQRCode`, `QRMatrix`): round basil dots and rounded position squares on the installer window's cream, a sprig of basil in the quiet zone and the Basil jar in the middle. It stays dark on light in both appearances, as cameras expect, and uses error correction H so the jar, about a quarter of its width, never stops it reading. Either button ends the announcement. Closing the popover by clicking away leaves the banner for later.
- **Each app links to the other.** The Mac: About → *Pesto for iPhone and iPad*, and Settings → Data → Sync. iOS: Settings → Support → *Pesto for Mac*, and the sync screen while sync is off (`copypesto.net`, the Mac download). Both links live in `CompanionApps`.
- **`apps.apple.com` joins the hosts a person opens.** Like `maps.apple.com` it is only ever handed to the browser or the App Store on a tap; Pesto fetches nothing from it. `NetworkGuardTests` lists it.

## Consequences
- The original plan's 45-day window was not built: once per person with a 30-clip floor already keeps it from being noise, and a clock adds state for no gain.
- The App Store id is compiled in. A new listing means a new release.
- Tested: `AppAnnouncementTests` (the entry, Mac only, shown at 30 clips and not 29, gone once dismissed, the companion links), `CompanionQRCodeTests` (the code reads as the App Store link sharp and shrunk to one pixel a point; a jar over 60% of the width failed it), `AnnouncementSnapshotTests` (banner and popover, light and dark), `NetworkGuardTests`.
- Not tested by a UI test: the popover on the banner. A hand check: scan the code with an iPhone.

## Docs affected
- `AGENTS.md` (security invariant 1), `README.md`, `docs/feature-reference.md`, `docs/guide/settings.md`, `decisions/README.md`
