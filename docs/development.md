# Developing Pesto

Everything a contributor needs: how the code is organized, how to build and test it, and the rules it holds itself to.
The user-facing overview is in the [README](../README.md); the system diagrams and module/security overview are in [architecture.md](architecture.md); the working agreement is [AGENTS.md](../AGENTS.md).

## Architecture

For detailed module dependency graphs, trust boundaries, capture/OCR/storage data flow, and sync/backup protocols, see [architecture.md](architecture.md).

```
Sources/
├── App/            — macOS entry point, AppDelegate, hotkey wiring, onboarding
├── Core/           — cross-platform business logic (no SwiftUI; macOS 15+ and iOS 18+; re-exports `PestoExtensionCore`)
│   ├── Model/        — value types everything shares; imports nothing else in Core
│   ├── Crypto/       — AES-GCM-256 blob encryption, HPKE SharedInbox, QuickInsert/Widget sealed files
│   ├── Imaging/      — bounded image decoding, SVG thumbnails
│   ├── Seeding/      — demo, marketing and benchmark histories
│   ├── Pasteboard/   — watcher, type detection, exclusion rules, sensitivity, OCR
│   ├── Storage/      — SwiftData models, ingest, retention, SyncFolderService, HistoryStore/Index
│   ├── Backup/       — chunked .pestobackup format, key store, automatic-backup policy
│   ├── Import/       — Paste/Alfred/CleanClip library readers, collection import, first-run samples
│   ├── Runtime/      — launch modes and the seams (defaults, pasteboard, paths) that keep tests off your machine
│   ├── Security/     — History Lock, authentication
│   ├── AI/           — on-device model access (Apple Intelligence only)
│   ├── Intelligence/, Search/ — suggestions and search by meaning
│   ├── Sync/         — encrypted append-only sync format, keys, 8-word pairing, high-water marks
│   ├── Paste/        — focus restoration, AX direct-write, CGEvent fallback
│   └── Predicate/    — smart-collection DSL
├── ExtensionCore/  — lean extension-safe subset (`PestoExtensionCore.framework`, zero SwiftData/Vision/AVFoundation/networking) linked by iOS extensions & `PestoCore`
├── CoreNetworking/ — link previews & GIF fetching (`PestoCoreNetworking`; linked only by host apps and `PestoMediaHelper.xpc`, never `PestoCore.framework`, `PestoExtensionCore.framework`, `PestoImageDecoder.xpc`, or extensions)
├── Features/       — macOS SwiftUI views (may import Core, never the reverse); `Marketing/` draws doc pictures
├── Mobile/         — the iPhone and iPad app (target `PestoMobile`, ADR 0020); never compiled into the Mac app
├── MobileAutoFill/ — iOS AutoFill extension (`PestoAutoFill`, text insertion from `QuickInsertFile`, ADR 0022)
├── MobileKeyboard/ — optional iOS keyboard extension (`PestoKeyboard`, ADR 0022)
├── MobileShare/    — iOS share extension (`PestoShare`, HPKE-sealed `SharedInbox`, ADR 0021)
├── MobileShared/   — shared iOS card & layout views compiled into `PestoMobileUI.framework` (embedded once in `PestoMobile`, linked by `PestoAutoFill` & `PestoKeyboard`)
├── MobileWidget/   — iOS WidgetKit extensions (`RecentClipsWidget`, `LockScreenClipsWidget`, `CopyClipIntent`, ADR 0023)
├── Widget/         — shared Recent Clips widget views and `WidgetSnapshotReader` (`PestoWidget` + `PestoControls`)
├── CLI/            — the `pesto` command-line tool (`make build-cli`)
├── Controls/       — the macOS Control Center & WidgetKit extension (`PestoControls`, ADR 0023)
├── Resources/      — Info.plists, entitlements, asset catalogs, localization catalogs, AppleScript `.sdef`
└── Shared/         — extensions and utilities, compiled into the Mac app and the iOS targets
```

SwiftPM (`Package.swift`) exposes `PestoExtensionCore` (`Sources/ExtensionCore`, lean extension-safe subset with zero SwiftData/Vision/AVFoundation/networking), `PestoCore` (`Sources/Core`, which re-exports `PestoExtensionCore`), `PestoCoreExtension` (extension-safe alias of `PestoExtensionCore`), and `PestoCoreNetworking` (`Sources/CoreNetworking`). `PestoCore` is tested without a built app by `make test-core`, including the SwiftData storage layer (`Core/Storage/Models`). SwiftData's macros need Xcode's toolchain, which every supported build uses. `PestoCore` builds for macOS 15 and iOS 18 (ADR 0020): what only a Mac can run is inside `#if os(macOS)`, and `xcodebuild build -scheme PestoCore -destination 'generic/platform=iOS Simulator'` checks the iOS side. On macOS, the app embeds `PestoCore.framework` (`PestoCoreMacFramework`) once in `Frameworks`, and XPC services and `PestoControls` link it without embedding via `@rpath`. On iOS, `PestoMobile` embeds three dynamic frameworks once in `Frameworks`: `PestoCore.framework` (`PestoCoreFramework`, app only), `PestoExtensionCore.framework` (`PestoExtensionCoreFramework`, linked by `PestoCore` and all four iOS extensions so extensions never link `PestoCore` or SwiftData), and `PestoMobileUI.framework` (`PestoMobileUIFramework`, linked by `PestoMobile`, `PestoAutoFill` and `PestoKeyboard`). `PestoCoreNetworkingMacLibrary` (app + `PestoMediaHelper`) and `PestoCoreNetworkingLibrary` (iOS app only) keep networking out of the shared frameworks and extensions. `PestoMobile` embeds `PestoShare`, `PestoAutoFill`, `PestoKeyboard`, and `PestoWidget`; `Pesto` embeds `PestoControls` (and compiles `Sources/Widget` when signed with both `SYNC_PROFILE` and `WIDGET_PROFILE`, ADR 0023). The hosted tests (`PestoTests`) are the ones that need the Mac app itself: its state, windows and launch. `AppDelegate`, `ClipboardCard` and `GridView` are split into `+Something.swift` extension files; preferences are typed `Setting` keys (ADR 0012); `AppState` is `@Observable` and the shelf's history is one `HistoryStore` (ADR 0007). The app build uses an `xcodegen`-generated project (`Pesto.yml`).

## Tech stack

| Layer | Choice |
|---|---|
| Language | Swift 6 (strict concurrency) |
| UI | SwiftUI + AppKit (`NSPanel`, `NSPasteboard`, Carbon hotkeys) |
| Persistence | SwiftData (`@Model`, `@Attribute(.externalStorage)`) |
| Encryption | CryptoKit AES-GCM-256, per-install key in the login Keychain (this device only) |
| Snapshot tests | swift-snapshot-testing |
| Auto-update | Sparkle 2.x, pinned by commit in `Pesto.yml` with swift-snapshot-testing; `make check-packages` compares both pins with the latest releases and known advisories, because Dependabot cannot read `Pesto.yml` (a `make build`, `make run` or `make install` build never starts it, so *Check for Updates…* there says so in a toast) |

## Development

```bash
# Prerequisites
export PATH="$(scripts/install-tools.sh):$PATH"   # the pinned xcodegen, swiftformat and swiftlint

# One-time: create a stable signing cert so Accessibility + Keychain
# permissions persist across rebuilds (otherwise macOS re-prompts every
# `make run` because each unsigned binary has a different CDHash).
make setup-signing   # prints what it changes in your login keychain and waits 5 s; see CONTRIBUTING.md

# All common tasks are available via make — run this to see them:
make help

make generate   # Regenerate Pesto.xcodeproj from Pesto.yml
make build      # generate + xcodebuild debug build (no signing)
make run        # build + sign with stable cert + open Pesto.app
make test-core  # swift test on PestoCore — fast, no Xcode project needed
make test       # xcodebuild hosted tests (snapshot + UITests skipped)
make build-mobile  # the iPhone and iPad app, for the simulator
make check-mobile-size  # archive the iOS app unsigned and check its size budget and that Core is one shared framework
make test-mobile   # its tests on an iPhone and an iPad simulator (needs an iOS simulator runtime)
make build-mobile-device DEVICE="My iPhone"  # signed for a connected device (or DEVICE_ID=<udid>; docs/ios-signing.md)
make test-mobile-ui  # its UI smoke tests, iPhone then iPad
make verify     # the full gate: lint, Core + hosted + UI tests, screenshots (docs/testing.md)
make lint       # swiftformat --lint + swiftlint --strict
make format     # auto-format all Swift sources
make clean      # remove .build/xcode
make clean-caches # safely clean build intermediates, DerivedData/Pesto-*, and benchmark caches
make prune      # list what old work left on disk; APPLY=1 deletes it (see below)

# Open in Xcode (for UI work or debugging)
open Pesto.xcodeproj
```

Every checkout builds into its own `.build`, so old worktrees add up to many gigabytes. `make prune` lists four things and deletes nothing: worktrees that are merged, clean and unused for two days; folders under `.build` that nothing has written to for seven days (SwiftPM's downloaded dependencies stay); gate runs and screenshots beyond the newest three; and Pesto's DerivedData folders whose project is gone. `make prune APPLY=1` deletes what it lists. Branches stay. A worktree or build folder with an archive or a disk image in it is kept, as is a worktree with an ignored file that is not build output. Simulators are not touched.

The git hooks run only what takes seconds: `pre-commit` formats the staged Swift files, sorts the decision index and runs SwiftLint; `pre-push` scans the new commits for secrets (`brew install gitleaks`). They run no tests, which CI does. Turn them on:

```bash
git config core.hooksPath .githooks
make setup-merge-drivers   # String Catalogs merge entry by entry (see "Merging")
```

## iOS app size

The iOS app embeds three dynamic frameworks once (`PestoCore.framework`, `PestoExtensionCore.framework` and `PestoMobileUI.framework`, ADR 0020) plus the app and four small extensions; the rest is mostly the four app icons (each in iPhone and iPad, default, dark and tinted looks). `make check-mobile-size` archives the app unsigned (Release, a generic device, so the binaries are stripped as in a real archive, with `STRIP_STYLE=non-global` on the shared frameworks) into `.build/size` and prints the size of the bundle, `Frameworks`, each extension and `Assets.car` (`scripts/check-ios-size.sh`). It fails when the bundle is over its budget (`IOS_SIZE_BUDGET_MB`, 30), when any of `PestoCore.framework`, `PestoExtensionCore.framework` or `PestoMobileUI.framework` is missing or duplicated in the bundle, when an extension links `PestoCore.framework` or SwiftData or defines a `PestoCore` symbol of its own (checking companion `.dSYM`s inside archives), when `PestoCore.framework`, `PestoExtensionCore.framework` or any extension carries a network symbol (in the binary or its companion `.dSYM`), links a network framework (`otool -L`) or imports a network symbol (`dyld_info -imports`), or when the app, an extension or a framework has no `PrivacyInfo.xcprivacy`. The figures are the sum of the file sizes, before App Thinning: the App Store's iPhone download leaves out the iPad half of the icons. The App Thinning Size Report needs a signed export (`docs/ios-signing.md`); read the App Store size on a TestFlight build to check it. There are no separate iPhone and iPad builds: App Store thinning already does that. `make check-macos-size` archives the macOS app unsigned (Release, with `-Osize` on the `Pesto` UI target, `-O` kept on `PestoCore.framework`, `STRIP_STYLE=non-global` on `PestoCore.framework`, and UI-test/benchmark seed fixtures compiled out of Release via `PESTO_TEST_HOOKS`) and checks its budget (`MACOS_SIZE_BUDGET_MB`, 50), that `PestoCore.framework` is embedded once with zero network symbols or frameworks, that no host/XPC/extension binary carries a duplicate copy of `PestoCore`, and that `PestoImageDecoder.xpc` and `PestoControls.appex` carry no network symbols (`scripts/check-macos-size.sh`). Both size checks run in CI on pull requests (`ios-size` on iOS-affecting changes, `macos-size` on code changes).

## Languages

Pesto ships in English only (ADR 0001): the macOS app, the iPhone and iPad apps and their extensions, the App Store listing and the website. The live String Catalogs in `Sources/Resources/` hold `en` and nothing else, and `LocalizationRoutingTests` fails on any other language there, so a half-translated language cannot return by accident. The earlier translations are parked in `localization/parked/<Catalog>.xcstrings`, outside every target.

To bring a language back:

1. Have a native speaker review it, every string and the App Store copy in `docs/app-store-localizations.md`. Machine-quality translations are why they were parked.
2. `make park-locales RESTORE=1` (`python3 scripts/park-locales.py --restore`) merges the parked translations into the live catalogs. Keys that no longer exist are reported and dropped.
3. Update `LocalizationRoutingTests`, add the language to `ASC_LOCALES` for the App Store upload, and add its slug to `PUBLISHED_LOCALE_SLUGS` in the website repository, the web equivalent of this list.
4. Write an ADR that supersedes 0001.

`make park-locales` parks again, and is safe to repeat. `make test-scripts` runs the script tests. `make remove-app-store-locales` lists the App Store Connect localizations outside `ASC_LOCALES` and deletes them only with `CONFIRM=1`.

## CI

The gate is `scripts/verify.sh`. The GitHub Actions workflow runs the Linux analytics
check on every push and pull request; the macOS gate (five parts, summed up by the `verify` check) runs on every pull request that changes code, tests, scripts or project files (including stacked branches), on pushes to `main`, and by hand (Actions tab, CI, Run workflow), on the
Xcode 27 runner image. A docs-only pull request runs only the repository scans (`repo-scans`). A green run leaves a marker keyed by the code-tree hash and iOS coverage (`verified-full-` or `verified-mac-`), so a re-run or rebase in the same or base ref's cache scope that changed no
code skips the macOS runners and reports success. The branch ruleset does not require branches to be up to date, so a merge
never re-runs another pull request's check; when code lands on `main`, the push run verifies the merged tree automatically. There the card snapshots, text recognition and a few hardware budgets are skipped (named in
`scripts/verify-allowed-skips.txt`); `scripts/verify.sh` on a Mac runs all of them. Its jobs (actions pinned to commit SHAs, lint tools
pinned in `scripts/tool-versions.env`):

| Job | What it checks |
|---|---|
| `detect-changes` | What changed (code, docs, iOS), the hash of the merge's code paths, and whether a matching green `verify` marker (`verified-full-` or `verified-mac-`) already exists (`seen`) |
| `no-analytics` | Grep for forbidden SDK imports (Sentry, Firebase, etc.) |
| `lint-core` | `scripts/verify.sh --no-ui --stage=core`: script tests, SwiftFormat + SwiftLint, then every SPM test (Core and Regression) |
| `build-hosted` | `--stage=app`: a Debug build with warnings as errors, then the hosted `PestoTests` |
| `ios-unit` | `--stage=mobile`: the iPhone app's unit tests, only when something the iPhone and iPad app builds from changed |
| `ios-size` | `make check-mobile-size`: iOS app size budget and extension framework boundaries (when iOS inputs changed) |
| `macos-size` | `make check-macos-size`: macOS app size budget, single shared `PestoCore.framework`, and networkless isolation (`PestoCore.framework`, `PestoImageDecoder.xpc`, `PestoControls.appex`) |
| `repo-scans` | `swift test --no-parallel --filter PestoRegressionTests` on docs-only pull requests or already-seen trees whose docs changed |
| `verify` | The check `main` requires. A Linux job that needs all five parts plus `repo-scans` and fails unless each one succeeded (a part may be skipped only when nothing it checks changed, or when `seen` says this content already passed). It also saves the marker |
| `benchmarks` | `scripts/bench-ci.sh`: CPU, memory, and latency regression shield sequenced after `CI` succeeds on `main` (`.github/workflows/benchmarks.yml`) |

The five parts run in three balanced lanes (at most three concurrent macOS runners per run: `build-hosted` → `macos-size`, `lint-core` → `ios-size`, and `ios-unit` alongside them) and re-run alone. "Re-run failed jobs" repeats only the part that failed (plus any downstream wave job that was skipped), plus `verify`, which then turns green. The other parts keep their results.

`scripts/verify.sh --stage=core|app|mobile` runs one part on a Mac the way CI does. The three stages together are exactly the steps of the whole gate, and with no `--stage` nothing changes. Each stage judges only its own tests, because `scripts/verify_judge.py` keeps one floor per kind of test run. A part cannot pass on another part's tests. Its logs are the `verify-logs-<part>` artifact. `detect-changes` looks up the marker from a Linux runner, so content that already passed starts no Mac at all.

CI caches one thing: SwiftPM's download store (`~/Library/Caches/org.swift.swiftpm`, the git clones of the pinned packages). The key is the hash of `Package.resolved`, `Pesto.resolved`, `Package.swift` and `Pesto.yml`, with no fallback key. The store holds no build product or test result, and SwiftPM checks out the revision a pin names. The cache saves cloning and cannot make a stale result pass. CI does not cache DerivedData or `.build`.

The release workflow (`.github/workflows/release.yml`, `docs/release.md`) asks for the maintainer's approval once. `verify-gate` runs first. Then one `release` job holds every secret. It saves the signed app and then the notarized DMG as artifacts of the run, so a re-run resumes from the last saved step without rebuilding. The app travels as a `ditto` zip, which keeps links, modes and the signature. Notarization retries in place through `scripts/retry.sh`.

The UI tests and snapshot tests drive real windows, so they run locally (`scripts/verify.sh`, `docs/testing.md`).

## Merging

`main`'s ruleset ("Branch protection") requires a pull request and the `verify` and `no-analytics` checks, with no
bypass. Retargeting a stacked pull request to `main` also triggers `.github/workflows/retarget.yml` so `main`'s ruleset
gets a fresh `verify` check on the head commit (hitting the `seen` marker if the tree already passed). A title or
description edit adds no `verify` result. (A merge queue
would also test each pull request against the newest `main`, but GitHub offers it only to repositories owned by an
organization.) `gh pr merge --squash --auto` merges a pull request the moment its checks pass.

Two files gain a little in nearly every pull request and conflicted on every merge (2026-11-25: five rounds):
`.gitattributes` keeps both sides' new rows of `decisions/README.md` (`merge=union`; run `make sort-decisions` if rows land out of number order — `DecisionReferenceTests` and the pre-commit hook verify it), and merges `*.xcstrings` entry by entry with `scripts/merge-xcstrings.py` once
`make setup-merge-drivers` has registered it in your clone. A string both sides changed differently is still a conflict
for a person. GitHub's own "This branch has conflicts" does not run custom drivers: merge `main` into the branch locally
(`git merge origin/main`), where they do, and push.

Prefer pull requests branched from `main`. A stack is fine for work that builds on work, but squash merging rewrites the
base's commits, so merge a stack bottom-up and merge `main` into the next branch at once.
Releasing is described in `docs/release.md`. Signing the iPhone and iPad app for a device, and what the developer portal needs, is in `docs/ios-signing.md`; the App Store listing, privacy answers and review notes are in `docs/app-store-ios.md`.

## Security invariants

The list, with the reasons, is under "Security invariants" in [AGENTS.md](../AGENTS.md); `decisions/` holds the ADRs
behind them. In short: no clip content goes to an AI service or to any host outside the short, enforced list in `AGENTS.md`, no analytics or third-party SDK, clip data encrypted at rest,
secrets masked on the shelf, built-in exclusions for password managers that only a timed per-app allowance can pass,
and AI only on the device.

## Project files

| File | Purpose |
|---|---|
| `AGENTS.md` | The working agreement for contributors and coding tools: conventions, pitfalls, security invariants. Subsystem notes live in `CLAUDE.md` files under `Sources/` (plain Markdown any tool can read) |
| `decisions/` | Architecture decision records |
| `docs/` | [architecture.md](architecture.md), the user guide (`guide/`), testing, release, performance budgets and design notes |
| `.claude/skills/` | Recipes for adding a pasteboard type or a smart-collection rule, and for keeping the notes true |
