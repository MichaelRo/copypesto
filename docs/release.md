# Releasing Pesto

The release steps (`make publish-release`, `make marketing-images`) are the maintainer's alone; a contributor never runs
them. The website takes what it needs from this repository on its own side. Dependabot watches the GitHub Actions only: Sparkle and swift-snapshot-testing are pinned
by commit in `Pesto.yml`, so `make check-packages` compares them with their releases and advisories before each release.

Pesto is distributed outside the Mac App Store as a disk image signed with a Developer ID and notarized by Apple
(`make release`, below). Only 1.0.0 shipped unsigned, with a self-signed "Pesto Release" identity; the two sections
headed "Historical" describe that path, which `make release-unsigned` still builds and `UnsignedReleaseRecipeTests`
still checks, and which is not how a release is made now.

## What a dry run proved before 1.0 (2026-09-25, unsigned)
A Release build (`CODE_SIGNING_ALLOWED=NO`) succeeds, embeds Sparkle, reports 1.0.0 (1), carries the compiled icon
(`Pesto.icns` + `Assets.car`) and the appcast URL and public key, and packages into a DMG with `hdiutil`. The release DMG is laid out by `scripts/make-dmg.sh` (Pesto, an Applications
shortcut and a background with an arrow); `make dmg-preview` builds an unsigned one to look at the window. It also caught
internal `CLAUDE.md` notes being copied into the app bundle (now excluded in `Pesto.yml`). Signing, notarization and
stapling were the parts that needed the Apple account, which now exists.

## What the gate checks about release (2026-10-03)
`scripts/verify.sh` builds the Release configuration unsigned, ad-hoc signs it with the hardened runtime and verifies the
bundle (`make release-check`); it cannot launch it, because an ad hoc signature fails library validation for Sparkle.
The Team ID reaches `xcodebuild archive` as `DEVELOPMENT_TEAM`, and `scripts/render-export-options.sh` fills
`exportOptions.plist` (it refuses anything but 10 letters and digits). Sparkle and SnapshotTesting are pinned by commit
in `Pesto.yml`, and `Pesto.resolved` holds every transitive revision (`make generate` restores it, `make
update-resolved` refreshes it: review the diff). CI installs SwiftFormat, SwiftLint and XcodeGen through
`scripts/install-tools.sh`, which checks each download's SHA-256 in `scripts/tool-versions.env`.

## Historical: one-time setup for the unsigned 1.0.0
1. **Release signing identity.** `make setup-release-signing` creates the self-signed "Pesto Release" identity once.
   Export its `.p12` and back it up with the Sparkle key (below), encrypted, in two places that are not this Mac: a new
   identity is a new signature, and a Mac that has the old one stops trusting updates less gracefully.
2. **Sparkle keys**: as in "One-time setup", step 3 (the same key signs the unsigned and the later releases; back
   it up before the first release).
3. **Where the appcast lives**: as in "One-time setup", step 4. `https://copypesto.net/appcast.xml` never changes.

## Choosing the version
`MARKETING_VERSION` follows semantic versioning, `major.minor.patch`, and `CURRENT_PROJECT_VERSION` goes up by one on every
release.
- **Patch** (1.1.0 to 1.1.1): fixes and polish only; no new thing a person can do, no changed behavior they would notice
  as a feature.
- **Minor** (1.0.1 to 1.1.0): a new feature or a changed behavior, with or without fixes. Two or more features in one
  release are still one minor step.
- **Major** (1.x to 2.0): a break, such as a stored-data migration that cannot be undone, a dropped macOS version, or a
  redesign of the product's core.
A patch number is never skipped to look bigger; a version that was never released does not count (1.0.1 to 1.1.2 would
imply a 1.1.1 nobody got).

## Historical: each release, unsigned (1.0.0 only)
1. Set `MARKETING_VERSION` and bump `CURRENT_PROJECT_VERSION` (an integer that only goes up) in `Pesto.yml`.
2. `scripts/verify.sh` is green, and the manual checklist in `docs/testing.md` ("Before a release") is done.
3. `make release-unsigned` builds the app, signs it with "Pesto Release" and writes `Pesto-<version>.dmg` and its
   `.sha256` file.
4. Sparkle signature: `sign_update <dmg>` prints `sparkle:edSignature` and `length`.
5. SHA-256: read the `.sha256` file, or `shasum -a 256 <dmg>`.
6. Put these in the GitHub release body of `MichaelRo/copypesto`: the commit or tag, the Xcode version
   (`xcodebuild -version`), the SHA-256 of the DMG, the `codesign -dv --verbose=2 /Applications/Pesto.app` lines, and
   the checks a person can run: `shasum -a 256 ~/Downloads/Pesto-<version>.dmg`, `codesign -dv --verbose=2
   /Applications/Pesto.app`, and the Open Anyway steps (`docs/guide/getting-started.md`, step 3). There is no `spctl` or
   `stapler` line: those apply to notarized builds. Build output is not reproducible bit for bit (signatures carry
   timestamps), so do not say it is.
7. Local update test before the release ships: install 1.0.0, serve a throwaway 1.0.1 from a local appcast, and Check
   for Updates. Pass: it updates, the history opens with no Keychain prompt, and paste still works without granting
   Accessibility again (`docs/testing.md`, "Before a release").
8. Upload the DMG to the GitHub release and publish the appcast, then check for updates from an older build. Do not
   turn on immutable releases yet (see below).

## One-time setup (needs an Apple Developer account)
1. **Developer ID Application certificate** in your login keychain, and your 10-character **Team ID**. `make archive`
   reads the team from `security find-identity`, or pass `APPLE_TEAM_ID=XXXXXXXXXX`.
2. **Notarization credentials**: `xcrun notarytool store-credentials pesto-notarytool` (Apple ID + app-specific password
   or an App Store Connect API key). The Makefile expects the profile name `pesto-notarytool`.
3. **Sparkle keys**: `generate_keys` from the Sparkle package prints the public EdDSA key (already in
   `Info.plist` as `SUPublicEDKey`); the private key lives in your keychain. Lose it and existing installs can't update. **Back it up before the first
   release:** `generate_keys -x <file>` exports it; keep the file encrypted, in two places that are not this Mac, and
   keep the Developer ID certificate (a `.p12` from Keychain Access) the same way. A key can be rotated only while the
   Developer ID team stays the same (Sparkle's publishing guide), so do not lose the team either. The registrar and
   Cloudflare accounts for `copypesto.net` get hardware-key two-factor, and the domain is registered for several years.
4. **Where the appcast lives.** `SUFeedURL` points at `https://copypesto.net/appcast.xml`, which returns 404 until the
   website is deployed: it builds `/appcast.xml` from its release notes (`src/content/releases/`). Every shipped copy polls this URL forever, so it must be live and
   must not move after the first public release. If it ever has to, keep a redirect on the old host.
5. **Without sync, no profile is needed**: `Pesto.entitlements` is empty. Backup is a file in a folder and needs nothing.
   Multi-device sync is described in ADR 0017 and below.

## The sync key in iCloud Keychain (optional; needs a provisioning profile)
Sync works without this: a Mac that is not signed for it keeps the sync key as a this-device item and joins another Mac
by recovery key or by approving it (eight words). With this, a second Mac signed in to the same Apple Account finds the key
by itself and sync needs no typing. It needs the data protection keychain, which needs `com.apple.application-identifier`,
a restricted entitlement that only a provisioning profile can authorize (Apple TN3137). Claiming it without the profile
makes macOS refuse to launch the app, which is why `PestoSync.entitlements` is used only when `SYNC_PROFILE` is set.
1. In the Apple Developer portal, Identifiers: register the explicit App ID `net.copypesto.pesto`. There is no Keychain
   Sharing capability to tick (it is an Xcode entitlement, not a portal one); the App ID already authorizes the keychain
   access group `<Team ID>.net.copypesto.pesto`. `scripts/check-sync-signing.sh` is what proves the profile carries it.
2. Profiles, Distribution, **Developer ID** (macOS), App ID `net.copypesto.pesto`, your Developer ID Application
   certificate. Download it and double-click it to install. Note its exact name.
3. `make export SYNC_PROFILE="<profile name>"` checks the signing without notarizing; `make release SYNC_PROFILE="<profile name>"`
   does the whole release. Only the app target takes the profile and `PestoSync.entitlements` (`PESTO_PROFILE` and
   `PESTO_ENTITLEMENTS` in `Pesto.yml`); the Controls extension is signed with the Developer ID certificate alone. The first
   check on 2026-10-30 passed (`sync signing ok: NBD55BZ3N4.net.copypesto.pesto`, strict `codesign` verify ok). It was not
   launched: a Developer ID build would read the same Keychain item as the daily build under another signature.
   Also: The archive then carries `PestoSync.entitlements` (the application
   identifier and the team), and the export signs manually with the profile (`scripts/render-export-options.sh`).
4. `scripts/check-sync-signing.sh <exported Pesto.app>` checks the embedded profile, the entitlement and the identifier.
   Then launch the stapled app once: an `AMFI ... No matching profile found` in the log means the profile does not match.
5. Two Macs, same Apple Account, iCloud Keychain on: turn on sync on one, then on the other; the second must join without
   any key typed. Also try it with iCloud Keychain off (Settings must say so) and with a second Apple Account (it must
   not find the key). Nothing here can be proved on one Mac.
A development build signed "Pesto Development" can never use the iCloud key, so it always takes the this-device path.

## The Mac widget (optional; needs two provisioning profiles)
The Recent Clips widget on the Mac (ADR 0023) exists only in a release signed with the sync profile above **and** a
profile for the Controls extension, which carries the widget. Without `WIDGET_PROFILE` nothing about the release
changes and the widget is not in the gallery. On macOS an app group claim that no profile authorizes clears the app's
"entitlements validated" flag, and the data protection keychain then refuses the sync key's iCloud item: never ship a
build that `scripts/check-widget-signing.sh` refuses.
1. Identifiers → App Groups: `group.net.copypesto.pesto` (already registered for iOS, `docs/ios-signing.md`; register
   it if it is not there).
2. Identifiers → App ID `net.copypesto.pesto`: tick **App Groups**, Configure, tick `group.net.copypesto.pesto`, Save.
   Then Profiles → the Developer ID profile used as `SYNC_PROFILE` ("Pesto Sync") → Edit → Save, so it is generated
   again with the group; download and double-click it.
3. Identifiers → + → App IDs → App, Bundle ID explicit `net.copypesto.pesto.controls`, description "Pesto Controls",
   capability **App Groups** (Configure: `group.net.copypesto.pesto`). Keychain Sharing needs no switch: a Mac profile
   authorizes `<Team ID>.*` Keychain groups (the "Pesto Sync" profile lists `NBD55BZ3N4.*`).
4. Profiles → + → Distribution → **Developer ID** → App ID `net.copypesto.pesto.controls` → the Developer ID
   Application certificate. Name it "Pesto Controls", download and double-click it.
5. Check both profiles before building: `security cms -D -i <file>.provisionprofile | plutil -extract Entitlements
   xml1 -o - -` must list `com.apple.security.application-groups` with `group.net.copypesto.pesto` by name and
   `keychain-access-groups` with `<Team ID>.*`. A profile that lists only `<Team ID>.*` for app groups may authorize it
   too (DTS says so for profiles made since June 2025), but `check-widget-signing.sh` refuses it; regenerate the
   profile after ticking the group, or check by hand with `launchctl procinfo <pid>` that the launched app's
   entitlements are validated.
6. `make export SYNC_PROFILE="Pesto Sync" WIDGET_PROFILE="Pesto Controls"` (or `make release` with both). With
   `WIDGET_PROFILE` set, the export step runs `scripts/check-sync-signing.sh` and `scripts/check-widget-signing.sh` on
   `.build/xcode/export/Pesto.app` itself and stops before notarizing when either refuses.
7. Hand checks on the exported, stapled app (`docs/testing.md`, "The Mac widget"): launch it once and look for `AMFI`
   or "No matching profile found" in the log; the widget is in the gallery (Edit Widgets); with a widget placed,
   `~/Library/Group Containers/group.net.copypesto.pesto/widget-snapshot.pestowidget` appears and starts with
   `PESTOWGT`; Copy, Show and Open from the widget; the lock and Hide Clip Contents empty it; sync still finds its key.

## Each release
1. Set `MARKETING_VERSION` and bump `CURRENT_PROJECT_VERSION` (an integer that only goes up) in `Pesto.yml`. Move the `## [Unreleased]` entries of `CHANGELOG.md` under a `## [<version>] - <date>` heading and add what is missing, following the release-notes voice in `docs/copy-guide.md` ("Release notes"); the website's release notes (step 6) tell the main changes in short, plain prose. That guide has a length limit for each. `ChangelogCoversReleaseTests` fails until the heading exists.
2. Run `/fact-check-docs` (`python3 scripts/docs_fact_check_packet.py` + two-way audit in `.claude/skills/fact-check-docs/SKILL.md`) to verify `README.md`, `docs/guide/`, `docs/feature-reference.md`, and `copypesto-website` have no missing features or stale claims.
   Then run `/pesto-qa` (`.claude/skills/pesto-qa/SKILL.md`): the released app, tried by ten kinds of people in throwaway copies. It starts with the bugs of the last report.
3. `make check-packages` shows no line starting `!!!`: it compares the two SwiftPM pins in `Pesto.yml` (Sparkle, swift-snapshot-testing) with their latest releases and with GitHub's Swift advisories, and prints the table. Dependabot cannot see `Pesto.yml`, so this is the only reminder. Keep each pin at the newest release that carries no known vulnerability; after a bump run `make update-resolved`, review `Pesto.resolved`, and do the Sparkle local update test below, and delete the stale module caches first (`rm -rf .build/*/Build/Intermediates.noindex/SwiftExplicitPrecompiledModules`): after the 2.10.1 bump `make install` and both benches failed with "Sparkle.framework/Headers/SUAppcastItem.h has been modified since the module file ... was built".
4. `scripts/verify.sh` is green, and the manual checklist in `docs/testing.md` is done.
   **Pictures and film, after the version bump and before the release, in this order** ([remaking-media.md](remaking-media.md) has every command on one page)**:**
   - `make pictures` retakes the README, guide and website pictures from one build and stamps the app commit
     (`docs/pictures.md`). It includes the Glass picture (`DocScreenshotTests.test_shelf_glass` -> `shelf-glass.png`), so
     it is retaken every release with the rest.
   - In the website repo, from the merged app commit: `scripts/marketing/copy-from-app.sh` (the website pictures) and
     `scripts/sync-from-app.sh` (the guide text and the guide pictures, `src/content/guide` and `src/assets/guide`),
     then `npm run verify`. The website's pictures must carry the same app commit as `docs/images/SOURCE`.
   - In the website repo (`copypesto-website`), run `video/pictures/make.sh all record` to regenerate the App Store pictures, artwork, moving header, previews, share/OG cards (`public/og.jpg` and `design/social/social-preview-1280x640.jpg`), and the website's short videos (`src/assets/demos/` and `public/video/*.vtt`). When the film itself needs updating, run `video/film/make-film.sh <new folder> record` (wide) and `video/film/make-film.sh <new folder> phone` (4:5), then `npm run film:publish -- video/film/cook/final/post`, copy the updated posters (`public/video/film-poster*.jpg`) to `docs/video/film-light.jpg` and `docs/video/film-dark.jpg`, and run `npm run verify` (`docs/remaking-media.md`).
5. `make release` (archive, export, notarize the app, build a DMG, sign, notarize and staple it). The pre-check `check-verify-receipt` verifies that no code or build configuration files (`Sources/`, `Tests/`, `Package.swift`, `Package.resolved`, `Pesto.yml`, `Pesto.resolved`, `scripts/`, `Makefile`) have changed since `make verify` ran. A receipt from `make verify-since-pass` counts too: the check works out again which steps could be carried over from the earlier whole gate (`docs/testing.md`).
   **Without a gate run (an explicit choice, never the default):** `PESTO_SKIP_VERIFY_RECEIPT=1 make release` skips the receipt check and prints a warning. Use it only when the tree differs from a gated one in nothing a person can run (documentation, pictures), or when the maintainer decides to ship without the hour-long gate; say so in the release notes of the pull request, because the proof that the shipped tree passed is then missing.
6. Sparkle signature: `sign_update <dmg>` prints `sparkle:edSignature` and `length`. Check the artifact with `make verify-download DMG=.build/xcode/export/Pesto-<version>.dmg`. In the website repo, add
   `src/content/releases/<version>.md`: front matter `version` (`MARKETING_VERSION`), `build` (`CURRENT_PROJECT_VERSION`),
   `date`, `dmgURL` (the GitHub release asset), `length`, `edSignature`, `sha256` (`shasum -a 256 <dmg>`) and
   `minimumSystemVersion`, and the release notes as the body (follow `docs/copy-guide.md` "Release notes" and `copypesto-website/docs/voice-and-lingo.md`, write UI paths as prose without literal arrows `→`, and avoid forbidden terms like "pinboard"). The same file feeds the changelog page and `/appcast.xml`, and
   `npm run verify` there checks the URL and the shape of every field. Merge that pull request into the website repo.
7. Create the GitHub release: upload `Pesto-<version>.dmg` and `Pesto-<version>.dmg.sha256` to the GitHub release `v<version>`, and publish it.
8. Deploy the website: `npm run deploy` from clean `main`, then `npm run check-live -- https://copypesto.net` to verify headers, CSP, and `/appcast.xml`.
9. Homebrew: once the GitHub release is live and `/appcast.xml` offers the version, run `scripts/bump-cask.sh <version>` (or `make release-cask`). The tap's bump workflow verifies the downloaded DMG (hash, signature, notarization) and opens a PR on `MichaelRo/homebrew-copypesto`. Merge that pull request, then test `brew upgrade --cask --greedy pesto`. The release is complete once the cask PR is merged.

## Checks that prove the artifact is right
```bash
codesign -dvvv Pesto.app          # Developer ID, your team, hardened runtime
codesign -dvvv Pesto.app/Contents/PlugIns/PestoControls.appex   # the Control Center extension: same team, sandboxed
spctl --assess --type execute -vv Pesto.app
xcrun stapler validate Pesto-<version>.dmg
curl -sI https://copypesto.net/appcast.xml | head -1   # 200
```

`.github/workflows/release.yml` can build the release on a runner instead of your Mac. It starts when you dispatch it from `main`, and then waits for your approval in the protected `release` environment. Two jobs run: `verify-gate` (no secrets), then `release`, which holds every secret behind that one approval (`ReleaseJobGraphTests`).

Live CI releases require `SPARKLE_PRIVATE_KEY` in the `release` environment (only `dry_run=true` may skip it). The workflow signs the DMG with Sparkle, writes `Pesto-<version>.dmg.sparkle`, and attaches the `.dmg`, `.sha256`, and `.sparkle` files to the GitHub Release. Website docs sync (`scripts/sync-from-app.sh` / `app-commit.json` in `copypesto-website`) and Homebrew's cask bump (`scripts/bump-cask.sh`) stay manual as part of the release PRs.

A runner cannot run the UI tests, so the proof that the full gate passed comes from your Mac: `scripts/verify.sh` writes its receipt as a git note on the commit it ran on. Push it before you release with `git push origin refs/notes/verify`. Both jobs fetch it, and `verify-gate` checks it before anything else, so a missing receipt fails in seconds instead of after the hour-long gate. When the gate ran on a branch that was then squash-merged, copy its note to the release commit with `git notes --ref=verify copy <gated commit> <release commit>`; the check accepts it only when nothing under the receipt's code paths changed in between. Dispatching with `skip_verify` skips the gate and the receipt together.

The `release` job archives and exports the signed app, notarizes and staples it, packages, signs, notarizes and staples the DMG, signs it for Sparkle and creates the GitHub release. Apple's notary service failing once is retried in place (`scripts/retry.sh`). The job saves the signed app and then the notarized DMG as artifacts of the run. A re-run ("Re-run failed jobs") asks for your approval again, then resumes from the last saved step without rebuilding or notarizing again, and keeps a GitHub release an earlier attempt made. `WorkflowSafetyTests` keeps signing and tag triggers out of every other workflow.

## When a release goes wrong

Each step leaves a clean boundary, so recovery depends on how far the run got (see `copypesto-website/docs/deploying.md` for the website side):

1. **Notarization succeeded, but GitHub Release creation or asset upload failed.**
   Click **Re-run failed jobs** on the workflow run and approve the `release` environment. The job downloads the saved `release-dmg` artifact, checks its SHA-256, skips rebuilding and notarizing, and finishes uploading any missing `.dmg`, `.sha256`, or `.sparkle` asset. If a release with that tag already holds a different DMG checksum, the job stops rather than mixing builds.
2. **The GitHub Release is published, but `/appcast.xml` is not deployed yet.**
   Existing installs stay on the prior version until `/appcast.xml` updates. Add `src/content/releases/<version>.md` in `copypesto-website`, verify it with `npm run verify-release -- <version>`, merge the PR, deploy (`npm run deploy`), and check live headers (`npm run check-live -- https://copypesto.net`). Only then run `scripts/bump-cask.sh`.
3. **`/appcast.xml` went live with a bad signature, byte length, or DMG URL.**
   Sparkle checks the EdDSA signature and byte length before installing, so it refuses the broken update safely. Fix the release entry in `copypesto-website`, run `npm run verify-release -- <version>` and `npm run verify`, and redeploy from clean `main`.
4. **A broken build shipped after `/appcast.xml` went live.**
   Never reuse a published `MARKETING_VERSION` or `CURRENT_PROJECT_VERSION`. Revert the new release entry in `copypesto-website` and redeploy right away to pause further auto-updates. Then fix the defect on `main`, bump to the next patch version and higher `CURRENT_PROJECT_VERSION` in `Pesto.yml`, run the full gate, and ship the patch release.
