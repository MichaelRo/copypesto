# 0104. The keyboard saves copies made while it is open

Status: Accepted (owner, 2026-12-03, after two device spikes: "Button + optional auto")

Amends ADR 0061 (the keyboard never reads `UIPasteboard`) and ADR 0047 (the inbox item format). The share extension, the inbox key and how the app drains the inbox are unchanged.

## Context
On iPhone, Pesto saves a copy only when Pesto opens. A person who copies in one app and pastes in another with the Pesto keyboard open never sees that copy among the keyboard's clips. The owner asked for it to appear there.

Two spikes on the owner's iPhone (iOS 26, Full Access on) found:
- Reading the change count and the types of a copy is silent.
- Reading its contents asks "Allow Paste" unless Settings → Apps → Pesto → Paste from Other Apps is set to Allow. Under Allow, a local copy reads silently. A Universal Clipboard copy (`com.apple.is-remote-clipboard`) shows iOS's "Pesto pasted from" banner.
- Apple's Paste button (`UIPasteControl`) works in a keyboard. A tap hands over the copy, text, picture or remote, with no prompt. Its label is Apple's and cannot be changed.
- A copy names no device. So "keep only copies from these devices" cannot be built (December 2 item 10). The owner's duplicate Mac copies came from Xcode's device pasteboard sync, which marks its copies `com.apple.coredevice.dtpasteboardd.sync` and nothing else.

## Decision
- **One setting on iPhone and iPad**, Settings → Keyboard & AutoFill → *Save copies*: Off, Paste Button (the default) or Automatically (`Setting.keyboardCapture`, `KeyboardCaptureMode`). *Include copies from other devices* (`Setting.keepsRemoteCopies`, off) decides a copy marked remote or by Xcode's sync (`KeyboardCapture.anotherDeviceMarkers`).
- **The app hands the choice to the keyboard inside the sealed quick-insert set** (`QuickInsertSet.capture`), so the keyboard reads no preference of its own. The set exists only while the keyboard or AutoFill is on, and capture is off unless the keyboard is (`Options.keyboardCapture`). A locked or emptied set still carries it: the keyboard saves while the History Lock is on, as the Mac's watcher does, and shows nothing.
- **The keyboard reads the pasteboard in one file**, `KeyboardClipboardCapture`, and only while it is visible with Full Access. Every half second it compares the change count, and for a new copy reads only its types and asks `KeyboardCapture.decide`. A copy with a concealed or transient marker, a type Pesto does not keep, or another device's copy the person does not keep is left alone. A copy made before the keyboard opened is not its own: Pesto offers it when it opens.
- **Paste Button:** the button shows in the chip row while a copy waits, and a tap saves it. **Automatically:** the keyboard reads the copy at once. If iOS answers with nothing (the person chose Ask and declined), the button shows instead.
- **What it saves goes into the app's inbox** (ADR 0047), sealed to the inbox's public key, read within a keyboard's memory: text up to 2 MB, a picture kept whole up to 8 MB or scaled to 2048 pixels (`InboxItemReader.Budget.keyboard`). The keyboard never gets the history key, the inbox's private key or the store. The app drains the inbox as it drains a share, and the clip records that it came from the clipboard, as one pasted into Pesto does, and whether it came from another device.
- **The inbox item format gains version 3** for a keyboard's item: a flags byte after the type says clipboard, remote and whether a source URL follows. The share extension still writes version 1 or 2, so an older Pesto reads every share. The parser refuses an unknown flag.
- **A saved text shows first among the recent clips** while the keyboard stays open (`KeyboardSavedCopy`, `QuickInsertSet.showing`), never a secret, a blank copy or one over the set's limit, and not while the set is locked. It lives only in the keyboard's memory. After the keyboard closes, the copy appears once Pesto has opened and added it.
- **The Mac** treats Xcode's device pasteboard sync as a copy from another device (a following pull request), so *Keep copies from other devices* decides it there too.

## Consequences
- With Paste Button, iOS never prompts. With Automatically and Pesto set to Allow, saving is silent for a local copy, and iOS shows its banner for a copy from another device.
- Saved copies show in the keyboard only until it closes. Showing them across keyboard sessions before Pesto opens would need a sealed file the keyboard writes, which is a follow-up with its own decision.
- The keyboard saves pictures but shows them only after Pesto opens.
- Tested: `KeyboardCaptureTests` (every mode, every concealed marker, both device markers, handled once, the set carrying capture only while the keyboard is on, saved copies first and never a secret), `SharedInboxTests` (version 3 round trip, shares still version 1 and 2, a damaged version 3 refused), `InboxDrainTests` (method and remote), `MobileQuickInsertTests` and `MobileHistoryLockTests` (capture written, kept when emptied and when locked), `KeyboardRenderingTests` (the button shows only while a copy waits), `EntitlementsTests` (one file reads the pasteboard and asks `KeyboardCapture` first).
- Not measured: the keyboard's memory with an 8 MB picture, and the button's look on a device. Both are hand checks.

## Docs affected
- `AGENTS.md` (security invariant 2, the inbox), `Sources/Mobile/CLAUDE.md` (the keyboard line), `docs/architecture.md`, `docs/design/ios-keyboard.md`
- `README.md`, `docs/guide/using-pesto.md`, `docs/guide/privacy-and-security.md`, `docs/feature-reference.md`, `decisions/README.md`
