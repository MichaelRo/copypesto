# Lessons from earlier runs

Read this before a run. Add to it after one (see "Learn from the run" in [SKILL.md](SKILL.md)).

## The virtual Mac

- 2026-12: without `LANG=en_US.UTF-8`, copied Hebrew arrives garbled.
- 2026-12: `osascript` for System Events hangs on a permission question. Use `ax` and `drive`.
- 2026-12: leave a second between copies, and about 1.3 seconds after `⇧⌘V`.
- 2026-12: `drive` can't send Home, End or Page Down. Even TextEdit gets nothing.
- 2026-12: buttons of the welcome sit lower on macOS 26 than on 15. Take a picture before you click by position.
- 2026-12: `install` puts Pesto in place quietly. To test the real first minute, `send` the disk image, mark it as downloaded (`xattr -w com.apple.quarantine`), and open it with the mouse.
- 2026-12: reading the accessibility tree again and again makes Pesto look frozen. Time things without it.

## Simulators

- 2026-12: someone must allow each Simulator in the app's panel, and the question expires. Ask while the maintainer is there.
- 2026-12: a masked card or a sync key can be in a picture. Look before you put it in the report.

## Method

- 2026-12: the `Settings & Defaults` part of `scripts/docs_fact_check_packet.py` can come out empty. Check defaults in `Setting.swift`.
- 2026-12: a default that changed for new installs stays old in some guide and website page. Search for the number in words too ("one month").
- 2026-12: a failed control means stop and count, not try again.
