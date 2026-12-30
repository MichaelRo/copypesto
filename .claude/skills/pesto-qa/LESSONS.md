# Lessons from earlier runs

Read this before a run. Add to it after one (see "Learn from the run" in [SKILL.md](SKILL.md)).

## The virtual Mac

- 2026-12: without `LANG=en_US.UTF-8`, copied Hebrew arrives garbled.
- 2026-12: `osascript` for System Events hangs on a permission question. Use `ax` and `drive`.
- 2026-12: leave a second between copies, and about 1.3 seconds after `⇧⌘V`.
- 2026-12: `drive` can't send Home, End or Page Down. Compile a ten-line `CGEvent` helper, `send` it, `chmod +x`, and run it there.
- 2026-12: `scroll` takes one number, below zero for down, after a `move`. A click below the window can hit the Dock.
- 2026-12: drag in parts (`down`, `glide`, `up`) with a pause before `up`. A drag in one jump is no drag.
- 2026-12: restart it with `run sh -c 'sudo -n /sbin/shutdown -r now'`. Never type its password into a system question.
- 2026-12: a window can exist with no size. When "nothing opens", look for 0×0 in `ax`.
- 2026-12: buttons of the welcome sit lower on macOS 26 than on 15. Take a picture before you click by position.
- 2026-12: `install` puts Pesto in place quietly. To test the real first minute, `send` the disk image, mark it as downloaded (`xattr -w com.apple.quarantine`), and open it with the mouse.
- 2026-12: reading the accessibility tree again and again makes Pesto look frozen. Time things without it.
- 2026-12: `run` expands `~` on your Mac, not in the virtual one. Wrap the command: `run sh -c '…'`.
- 2026-12: the shelf keeps the last search. Press `⌘A` before you type a new one.
- 2026-12: some apps save their history only when they quit properly. Quit them, don't kill them, before you read their files.
- 2026-12: `-UITestMode` switches off global shortcuts, link previews, reading text in pictures, and the lock's timer. Turn picture reading on with `PESTO_UITEST_READ_PICTURES=1`, and test the rest with the release.
- 2026-12: when you can't install or sign in to an app, use a stand-in: a tiny app with its bundle ID that copies with its markers. Open it before Pesto starts.
- 2026-12: a virtual display app gives the virtual Mac a second screen. A local page with `getDisplayMedia` shares the screen like a video call.
- 2026-12: to see how busy Pesto is at rest, close its windows and read `ps -o cputime` twice, half a minute apart.
- 2026-12: detach prior `/Volumes/Pesto*` mounts before attaching a new DMG, or `Pesto 1` installs the old copy.
- 2026-12: use Apple Development signing (not `CODE_SIGN_IDENTITY="-"`) for macOS `-UITestMode` XCUITest runs so TCC allows container access; sign Release QA DMGs ad-hoc without `--options runtime` so embedded Sparkle loads.
- 2026-12: check for the running dot under the Dock icon on macOS 15+, not just icon presence (Recent Apps keeps it visible).

## Simulators

- 2026-12: someone must allow each Simulator in the app's panel, and the question expires. Ask while the maintainer is there.
- 2026-12: a masked card or a sync key can be in a picture. Look before you put it in the report.
- 2026-12: a Simulator can mirror the Mac's clipboard. Never press Paste there. Type notes instead.
- 2026-12: Face ID can be tested. Enroll and answer with `simctl spawn <device> notifyutil -p com.apple.BiometricKit_Sim.pearl.match`, or `.nomatch`. Say "pretend Face ID" in the report.
- 2026-12: Pesto's AutoFill is in a field's menu under AutoFill, Passwords. Try it in a web form, because Reminders drops its empty row.
- 2026-12: step through all text sizes with `simctl ui <device> content_size`, not only the largest. Do the same for the Home Screen's Dark, Clear and Tinted.
- 2026-12: the share sheet slides in for a second. Take the picture after it stops, or the tap lands beside it.
- 2026-12: open Pesto with `simctl launch`, not with a `pesto://` link.
- 2026-12: for another language, add its keyboard with `simctl spawn <device> defaults write -g AppleKeyboards`, restart the Simulator, and press the real keys.
- 2026-12: for keys, arrows and gestures write a temporary test in `Tests/PestoMobileUITests` (`typeKey`, `press(forDuration:thenDragTo:)`). Run `make generate`, build once, run `test-without-building` on two Simulators at once, and delete the file. Never let it tap Paste.
- 2026-12: two Simulators can sync live. Give both the same folder on the Mac in `PESTO_UITEST_SYNC_FOLDER`, and let the tests signal each other with small files.
- 2026-12: Simulators have no Notes app. A new event in Calendar is a good place for Pesto's keyboard. Answer its notification question first.
- 2026-12: outside test mode, a UI test on iPad can wait a minute for each tap. Keep those tests short.

## Method

- 2026-12: go through the maintainer's hand checks (`scripts/handchecks`, `docs/testing.md`) one by one. "Needs a real device" is often only half true.
- 2026-12: test a setting from every place it should work, not only from the screen where you turned it on.
- 2026-12: look at each picture again before it goes in the report. One showed another app.
- 2026-12: the `Settings & Defaults` part of `scripts/docs_fact_check_packet.py` can come out empty. Check defaults in `Setting.swift`.
- 2026-12: a default that changed for new installs stays old in some guide and website page. Search for the number in words too ("one month").
- 2026-12: a failed control means stop and count, not try again.
- 2026-12: test imports with the real apps, not with invented libraries. Invented ones only prove that the reader reads what we imagined.
- 2026-12: copy an app's whole neighborhood, not only its database. Pictures and long texts often sit in a folder beside it.
- 2026-12: after an import compare lengths and picture sizes. A clip that was cut still counts as one clip.
- 2026-12: the same app has another bundle ID when it comes from the App Store, Setapp, or its own website. Check each.
- 2026-12: a copy isn't tested until you paste it somewhere.
- 2026-12: when a picture looks wrong, repeat the exact steps, then remove one step at a time. A shorter version that looks right proves nothing about the long one.
- 2026-12: the hand-check board can be older than the app. Compare it with the code and the decisions in `decisions` before you call something a failure.
