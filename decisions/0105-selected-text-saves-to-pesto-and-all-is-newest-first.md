# 0105. Selected text saves to Pesto, and the keyboard's All is newest first

Status: Accepted (owner, 2026-12-03, after a device test: "Selection saves to Pesto", "Newest first")

Supersedes the word search of ADR 0062 (the keyboard searched with the last word before the caret and replaced it on insert) and ADR 0066's Return that inserts the first match. Amends ADR 0062's All order. ADR 0063's search page is unchanged.

## Context
The keyboard read the word before the caret, or the selected text, and narrowed its row to the clips that matched it, under a chip with the word in quotes. On a device the owner found it confusing:
- The chip appeared for any word, also half a word, and it was unclear what it was for.
- A clip the keyboard had just saved showed alone under the chip, as if it were a search result.
- The chip's X hid the word for good: the same word never showed again.

The owner also found that All listed pinned clips and snippets first, so a clip copied a moment ago sat behind them.

## Decision
- **No search from the field.** The keyboard no longer reads the text before or after the caret. Search is the search key's page alone (ADR 0063). `KeyboardWord`, the quoted chip, the replacement on insert and Return's Insert are removed; Return types a new line.
- **Selected text offers Save Selection.** When the person selects text in the app, a *Save Selection* chip leads the chips (`KeyboardSelection.saveable`: the selection without the blank space around it, never blank, at most 2 MB, the size the keyboard reads a copy at). A tap seals it into the app's inbox as a share is sealed (ADR 0047), shows it in the keyboard as ADR 0104's saved copies are shown, and says *Saved*. The chip goes until the person selects something else. Inserting a clip over a selection replaces it, as any typing does.
- **The selection is read from the field each time and kept only by saving it.** It never touches the clipboard.
- **All is newest first** (`KeyboardMenu.entries(for: .all)`), as the shelf's All: a pinned clip or a snippet sits where it was last used and keeps its glyph. Equal dates keep the set's order.

## Consequences
- Text expansion from a typed word is gone. A person who relied on it uses the search key or Pinned and Snippets.
- The keyboard reads less of the app's field: only the selection, and only to offer saving it.
- Tested: `KeyboardSelectionTests` (trimmed, lines kept, blank and oversize refused), `KeyboardMenuTests` (All newest first whatever the section, failed before the change), `KeyboardRenderingTests` (the chip draws with a selection).
- Not tested by a UI test: the tap on the chip on a device. A hand check.

## Docs affected
- `Sources/Mobile/CLAUDE.md`, `docs/design/ios-keyboard.md`, `docs/design/ios-library.md`, `docs/design/search-and-return.md`, `docs/testing.md`, `docs/app-store-ios.md`, `docs/feature-reference.md`, `docs/guide/using-pesto.md`, `decisions/README.md`
