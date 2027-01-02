---
name: pesto-qa
description: Black-box QA and UX audit of the released Pesto on Mac, iPhone and iPad, done as ten different people, in throwaway copies that never touch the maintainer's own clips. Use before a release or when asked to test, audit or try Pesto like a user.
---

# Pesto QA and UX audit

Behave like a person who has never seen the code. Judge what is on screen. Read source only after a problem is written down, to name its likely cause. Fix nothing: the result is a report, and the maintainer chooses what goes to the backlog.

At a release, run three things in this order: `/fact-check-docs`, this skill, then the pictures and films ([docs/remaking-media.md](../../../docs/remaking-media.md)).

Ask for a smaller run by naming it: "only the last report's bugs", "only macOS 26", "only the switcher", or "adversarial" (personas 1 + 11–15). A full run takes about four hours.

## The walls

**A normal development build opens the maintainer's real history.** It shares the installed app's name, preferences, Keychain key and folder. On this Mac:

- Never run `make run`, `make install`, `make capture-real`, any `make reset-…`, or anything with `PESTO_DEV_RESET`. Never open an installed Pesto, or a built `Pesto.app` without `-UITestMode`.
- Never use the `pesto` command, `pesto://` links, AppleScript, Apple's Shortcuts or the Services menu against Pesto. They reach the real copy. Test them in the virtual Mac.
- Never read or change `~/Library/Application Support/net.copypesto.pesto`, the `net.copypesto.pesto` preferences, or Pesto's Keychain items.
- Never read this Mac's clipboard. Never set `PESTO_UITEST_REAL_PASTE` or `PESTO_UITEST_REAL_DEVICE`.
- Never sign in to an Apple Account, and never run `make test-icloud-delivery`.
- Never send hostile, fuzzed, or spoofed traffic to real external domains — keep all crafted URLs and payloads strictly local (`.test`, `localhost`, or local files).
- Take pictures of one window or one Simulator, never of the whole screen.

Check them before the first person and again at the end:

1. `stat -f %m "$HOME/Library/Application Support/net.copypesto.pesto"` gives the same number, unless the real Pesto was running.
2. `pgrep -x Pesto`: a path with `CoreSimulator` is a Simulator. Leave any other copy alone.
3. The Mac's clipboard change count (`NSPasteboard.general.changeCount`, a number that shows no content) does not move when you copy inside a Simulator.

If something can't be tested inside the walls, list it as not covered.

## Where to test

| Place | Good for |
|---|---|
| **A virtual Mac** (`scripts/qa-vm`, below) | The real Mac app: first launch, permissions, `⇧⌘V`, real pasting, the menu bar, automation, importing, updating |
| **`-UITestMode` on this Mac**, with its own `PESTO_UITEST_DIR` (a folder name that starts with `pesto-`) and `PESTO_UITEST_SESSION` | How Pesto looks on this macOS. Seeds are in `docs/testing.md`. It has no global shortcut, real paste or link previews: those are not bugs |
| **Simulators you create**, named `Pesto QA iPhone` and `Pesto QA iPad` | iPhone and iPad. Someone must allow them in the app's Simulator panel, so ask at the start and not halfway |

- Work in a git worktree of your own, from `origin/main`.
- On the Mac test the newest public release, because that is what people download. Build the iPhone and iPad app from `origin/main`. When asked to test unreleased `main`, build a Release QA DMG from `origin/main` (and audit the website's `main` branch against it). Name the version in every finding, and check whether `origin/main` already fixes it.
- **Test the oldest macOS Pesto supports, the newest, and the one between.** A window can work on one and fail on another, and the repository's tests run on the newest only.
- **`-UITestMode` and Simulator seeds:** Pair `basic` or `marketing` with **`PESTO_UITEST_SEED=realistic`** (`RealisticSeed`, cross-platform on macOS and iOS/iPadOS) whenever checking card faces, scrolling, memory, or visual polish — it packs heavy 15–65 KB JSON/logs, animated GIFs, every picture aspect ratio and adaptive matte, RTL Hebrew/Arabic, tables, Markdown, valid snippets, all secret/cover states, all 10 file families/stacks/missing/remote states, and manual/smart/locked collections into one feed. Keep `mixed` for benchmark comparisons only (never mutate it).
- Before heavy work run `mac-lock status` (without that tool, `pgrep -fl 'xcodebuild|filmrender'`) and wait while `heavy` is held. Start a UI test with `mac-lock run heavy screen -- …`, and a Simulator test with `mac-lock run heavy -- …`. `qa-vm` takes its own lock: one virtual Mac per checkout, and two on the Mac.

### The virtual Mac

`Q=.claude/skills/pesto-qa/scripts/qa-vm`

```bash
$Q start pesto-macos15-sip-off     # a copy, ready in about 20 seconds (images: scripts/vm/README.md)
$Q install ~/Downloads/Pesto-1.13.0.dmg
$Q open
$Q run sh -c 'LANG=en_US.UTF-8 ~/pasteboard text "letter A"'
$Q drive key cmd+shift+v sleep 1.5 shot shelf      # .build/qa/shots/shelf_s.png: one pixel is one point
$Q run sh -c '~/ax net.copypesto.pesto'            # what VoiceOver has to work with
$Q run sh -c '~/keyboard com.apple.keylayout.Hebrew'
$Q log ShelfActions 5m
$Q delete
```

For macOS 26: `tart pull ghcr.io/cirruslabs/macos-tahoe-base:latest --concurrency 24` (27 GB), then `$Q start` with that name. It already has SIP off.

[LESSONS.md](LESSONS.md) says what goes wrong with these tools. Read it first, so that you don't report your own mistakes as bugs.

## The people

The beginner goes first, before you read the guide, because you can only be new once. Then recheck every bug of the last report. Then the rest, in any order.

| # | Who | What they do | Where |
|---|---|---|---|
| 1 | **Clueless first-timer** | Non-technical user who has never used a clipboard manager and doesn't know what "menu bar utility", "Accessibility", "Keychain", "snippet", or "smart collection" mean. Runs FIRST before reading any guide, README, or code: installs, gets through setup, copies text/link/picture, figures out how to find/paste/pin/delete. Writes down every "what now?", wrong click, unexplained prompt, and moment they would uninstall | all three |
| 2 | **Phone person** | One hand, always interrupted: Paste, Share, keyboard with and without Full Access, AutoFill, widgets, landscape, offline | iPhone, iPad |
| 3 | **Keyboard user** | Never touches the mouse. Opens, searches, moves, pastes, pins, files, edits, deletes, undoes. Tries **every** shortcut on the first, middle and last clip, and checks *which* clip it acted on | Mac, iPad |
| 4 | **VoiceOver user** | Turns VoiceOver on and reads its captions. Then the accessibility tree of each main screen: missing, doubled or misplaced labels. Largest text, Reduce Motion, Increase Contrast | all three |
| 5 | **Skeptic who breaks things** | Takes each privacy sentence and tries to catch it lying. Then 5,000 clips, huge pictures, odd files, quitting midway, damaged backups, wrong passphrases | all three |
| 6 | **Switcher** | Comes from another clipboard app with a big library. Counts clips before the import, after it, and after a restart | Mac |
| 7 | **All-day Hebrew writer** | Keeps the Hebrew keyboard on. Every shortcut again, search, mixed text, alignment in every window | Mac, iPhone |
| 8 | **Security reviewer** | Watches the network, the files on disk, the log and the clipboard markers, each with a control that proves the test can see something | Mac |
| 9 | **Literal editor** | Does exactly what the guide and the website say, line by line. Can the reader know this? Is it true today? Do two pages agree? | guide, website |
| 10 | **Designer** | Last, on the pictures of the others: spacing, cut text, measured contrast, icons, light and dark, the three devices side by side | all three |

### Adversarial, chaos & speed-run personas (optional — ask for "adversarial" or run personas 1 + 11–15)

Keep all attacks strictly inside the throwaway VM, `-UITestMode` temp folder, and QA Simulators, using only local `.test` / `localhost` / synthetic files. Never write exploits or open bugs into the public `copypesto` repository.

| # | Who | What they do | Where |
|---|---|---|---|
| 11 | **Chaotic / clumsy user** | Uses Pesto wrong on purpose (no guide): mashes shortcuts and right-clicks mid-drag, mid-rename, or mid-animation; opens Shelf, Floating Window, Clip Window, Settings, and Quick Look at once; `kill -9` mid-import or restore; yanks sync/backup folder permissions mid-write; feeds 50 MB text, 0-byte files, 500-char names, and extreme window/card/text sizes | all three |
| 12 | **Hostile input & parser breaker** | Fuzzes card faces (`LinkShape`, JSON, CSV/TSV, CLI/HTTP, diffs, stack traces, entities, glyphs), media decoders (GIF, SVG, huge images), and `.pesto` / third-party importers with spoofed URLs (`user@host`, punycode, 100 KB URLs), 500-level JSON, 10k-column tables, NUL bytes, Unicode bidi overrides (`U+202E`), malformed/polyglot media, and path-traversal filenames | all three |
| 13 | **Local attacker & lock-bypass snooper** | Tries to extract plaintext secrets, locked collections, or covered clips without Touch ID / Face ID / password via SQLite/blobs on disk, `last-item.json`, `learned-sensitivity.sealed`, `widget-snapshot.pestowidget`, `quick-insert*`, `share-collections.pestoshare`, `pesto://` URLs, CLI/AppleScript, drag-and-drop, Quick Look, Copy As, Export, Unified Logs, app-switcher snapshots, and tampered/replayed sync or backup files (or rolled-back clock) | all three |
| 14 | **UI-spoofing tester** | Copies deceptive content (bidi overrides, hidden whitespace in CLI/`curl` cards, fake `{{placeholders}}` in ordinary clips, lookalike "Hidden" / "Locked" / "On another device" text) to check whether a card face can mislead a user about what will actually paste | all three |
| 15 | **Impatient speed-runner** | Uses Pesto as fast as possible with zero pauses: `⌘C` → `⇧⌘V` → `⌘F` → types within ~150 ms → `Return`, `⌘A` in an empty search field, double-toggles `⇧⌘V`, hits `Skip`/`Esc` on every prompt, and switches apps mid-action to expose focus, animation, and keystroke-drop races | Mac, iPad |

After the beginner, read the guide and the list of known bugs. Do not report those again.

**Between devices:** sync through one invented local folder, never iCloud (`scripts/test-cross-platform-sync.sh` shows how). A new clip, a clip copied again, an edit, a pin, a delete, Clear History, a secret and a file, in both directions. A wrong key. Leaving and resetting. A backup made on one device and opened on another. Same thing, same name on all three?

**Imports:** every app that Pesto offers to import from, one at a time, each with the real app in the virtual Mac: install it, copy invented clips, and quit it. Use the newest version and the oldest one you can still download. Invent a library only when the app can't run there, and say so. For each, write down: clips in the source, clips after the import, clips after a restart, the length of a long text, and what happened to pins, folders, dates, pictures and Hebrew text. Write down the app's bundle ID and the real path of its library. Also a library that is empty, damaged, or open in the other app. End with a verdict: keep, fix, or drop.

**Over time:** update from a release three or more versions old, with a full history, through Check for Updates. Everything must still be there. Then copy a few hundred clips in a minute and watch the memory.

## Before you call it a bug

1. Reproduce it twice from a clean start. Keep "confirmed" and "seen once" apart.
2. **Run a control.** Do the same thing where it should work. When a control fails too, stop and count: ten tries, written down. A control that failed is how the first audit found its worst bug.
3. Blame your tools first. Look at the picture, not only at the tree.
4. Read Pesto's own log. It often names the cause.

## The report

Write it to `docs/audits/<first day>/QA-AUDIT.md` in the website's repository (`copypesto-website`), with pictures beside it, and add a line to `docs/audits/README.md` there. That repository is private and this one is public: open bugs are the maintainer's to publish. The last report is there too.

- Versions and systems, then **the five that matter most**, in plain words.
- **Bugs**, ranked and numbered. For each: who hit it, how bad, version, exact steps, what you see, what you expected, likely cause with file and line, and the test that would catch it. A picture for each.
- **The last report's bugs:** fixed, still there, or not checked.
- **Guide and website:** wrong claim, where it stands, what is true.
- **UX opinions**, ranked, apart from the bugs.
- **One short paragraph per person:** would they keep Pesto, and what nearly made them leave?
- **Coverage:** a table of people and devices, and what was not covered. Always true here: real iCloud, a real iPhone or iPad, Touch ID and Face ID.
- **The walls:** how you checked them.

Say first, in three lines: the riskiest unknown, what must not break, and what you will not do. Stop after four hours of work, or when two people in a row find nothing new.

## Learn from the run

The last step of every run is to make the next one better. Change this skill in a pull request of its own, for the maintainer to approve:

- **Add to [LESSONS.md](LESSONS.md)** whatever fooled you or cost more than ten minutes, with the date. One or two lines each.
- **Correct or delete** a lesson, a command or a rule that turned out wrong. Keep the file under 60 lines.
- **Change the people** when one found nothing in two runs, or when a finding shows that somebody is missing.
- **Ask of every confirmed bug:** could a test in the repository have caught it? Name the test in the report. If this skill missed a bug that a user reported later, add the step that would have found it.
- The walls may only get stricter. Only the maintainer loosens them.
- This repository is public. Write no open bugs, names or private paths here. Those belong in the report.

At the end delete only what you made: the virtual Mac (`$Q delete`), your Simulators and your worktree.
