# 0106. The iPhone app is announced once on the Mac, and each app links to the other

Status: Accepted (owner, 2026-12-03: "Mac only", "once per person", "an App Store button and a QR code", `apps.apple.com` allowed)

Amends ADR 0005's list of hosts a person may open.

## Context
Pesto for iPhone and iPad is on the App Store, and a Mac person has no way to learn that from the app. The announcement catalog (`AppAnnouncement.catalog`) has been empty since it was built. The Mac has no camera link to a phone, so a plain App Store button opens the listing on the wrong device.

## Decision
- **One announcement, Mac only, once.** `AppAnnouncement.iPhoneLaunch` (id `ios-launch`) shows on the shelf's banner when the history holds at least 30 clips, after onboarding, never in a UI test or while the History Lock is on (the rules `AnnouncementPolicy` already has). Dismissed, opened or finished, it never returns (`Setting.dismissedAnnouncementIDs`). No time limit: a person who opens the shelf a year later still sees it once.
- **A QR code beside the button.** *Get the App* opens a popover on the banner with a QR code of the App Store link, drawn on the Mac with Core Image (`CompanionQRCode`), *Open App Store* and *Done*. Either button ends the announcement. Closing the popover by clicking away leaves the banner for later.
- **Each app links to the other.** The Mac: About → *Pesto for iPhone and iPad*, and Settings → Data → Sync. iOS: Settings → Support → *Pesto for Mac*, and the sync screen while sync is off (`copypesto.net`, the Mac download). Both links live in `CompanionApps`.
- **`apps.apple.com` joins the hosts a person opens.** Like `maps.apple.com` it is only ever handed to the browser or the App Store on a tap; Pesto fetches nothing from it. `NetworkGuardTests` lists it.

## Consequences
- The original plan's 45-day window was not built: once per person with a 30-clip floor already keeps it from being noise, and a clock adds state for no gain.
- The App Store id is compiled in. A new listing means a new release.
- Tested: `AppAnnouncementTests` (the entry, Mac only, shown at 30 clips and not 29, gone once dismissed, the companion links), `CompanionQRCodeTests` (the code a camera reads is the App Store link), `NetworkGuardTests`.
- Not tested by a UI test: the popover on the banner. A hand check: scan the code with an iPhone.

## Docs affected
- `AGENTS.md` (security invariant 1), `README.md`, `docs/feature-reference.md`, `docs/guide/settings.md`, `decisions/README.md`
