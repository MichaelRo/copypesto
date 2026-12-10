# 0119. The keyboard drops its Save button

Status: Accepted (owner, 2026-12-10)

Amends ADR 0104. Automatic saving, the inbox, the keyboard's additions file and Save Selection (ADR 0105) are unchanged.

## Context
ADR 0104 gave the keyboard a Save chip, on by default. While a copy waited, it showed Apple's paste control as an icon with "Save" beside it, and a tap saved the copy without iOS's paste prompt. On the owner's iPhone it read as a second, broken Save Selection. It sat next to that chip and said nearly the same thing. With text selected it seemed to do nothing, because it saves the clipboard, not the selection. Its icon also spilled out of its capsule. The owner decided the keyboard does not need it.

## Decision
- **No paste control in the keyboard.** `KeyboardPasteButton`, the controller's `paste(itemProviders:)` and its paste configuration are gone, and the chip row shows only a save's notice for a moment (`KeyboardCaptureChip`).
- **The setting is Off or Automatically, off by default** (`KeyboardCaptureMode`, `Setting.keyboardCapture`). The Settings and setup toggle *Save automatically* is unchanged. A stored "button", and a sealed set written by an older Pesto that says "button", reads as off, so no copy is read without the person's choice.
- **`KeyboardCapture.decide` returns save or nothing.** Off never reads a copy's contents. Automatically saves a new copy as before; a read iOS declines now leaves the copy alone instead of falling back to the button. A copy already on the clipboard when the keyboard opens is left alone.

## Consequences
- With the default, the keyboard never reads a copy's contents. A copy reaches Pesto when Pesto opens, as on a phone without the keyboard. Selected text is still saved with Save Selection.
- A person who used the Save chip now turns on *Save automatically* and sets *Paste from Other Apps* to Allow to save copies from the keyboard.
- Tested: `KeyboardCaptureTests` (two modes, a stored or sealed "button" reads as off, checked to fail without the tolerant decoder), `KeyboardRenderingTests` (no paste control in the chip row, the notice still shows), `MobileQuickInsertTests`.

## Docs affected
- `Sources/Mobile/CLAUDE.md` (the keyboard line), `docs/design/ios-keyboard.md`, `docs/app-store-ios.md`
- `docs/guide/using-pesto.md`, `docs/guide/privacy-and-security.md`, `decisions/README.md`
