# 0009. The Mac shelf pastes cleanly, searches in one three-zone Find bar, offers a non-activating hover card, and splits clips into stacks

Status: Accepted

## Context
Choosing a clip on the Mac shelf must land it reliably in the previously frontmost app without stray clicks pasting by
accident, without shifting cards when opening Find or showing an offer, and without leaking covered content through a
hover card, menu transform or stack panel.

## Decision
**Three-tier paste (`PasteCoordinator.executePaste`) and focus restoration:**
1. **Accessibility direct write** (`AccessibilityWriter`, off main actor) for text up to 200,000 bytes
   (`PasteCoordinator.directWriteLimit`) when Accessibility is granted and the target element is settable.
2. **Synthesized ⌘V** (`KeystrokeSynthesizer`, layout-aware `KeyboardLayoutKeyCode`) when `CGPreflightPostEventAccess()`
   or Accessibility allows it and the captured target is still frontmost.
3. **Toast fallback** ("Press ⌘V to paste"); the payload is already on the pasteboard.

`FocusRestoration.waitForKeyboardFocus` polls `SystemKeyboardFocusProbe` every 5 ms (500 ms ceiling; 200 ms on
activation notification) until the target holds keyboard focus; the shelf hides in `PanelMotion.hideDuration` (0.12 s).
Every paste runs through `PasteTaskTracker` (canceled on sleep/wake/lock) and `OwnWriteGate` (`AppState.writeToPasteboard`)
so the watcher never re-ingests Pesto's own writes. Pasted secrets use `AppState.beginWrite(protected: true)`
(`.currentHostOnly`, concealed, cleared after `secretClearDelay` 30 s).

**Clicks, keyboard navigation & Find bar:**
- `ShelfTap.route` (`Core/Paste/ShelfActions.swift`): single click focuses; double click pastes; ⌘-click / ⇧-click
  select (single click toggles while a selection exists). VoiceOver activates in one step (`ShelfClick.activate`).
  Quick menu and floating window keep single-click action. Hover requires > 4 pt pointer motion.
- `ClickHintPolicy` shows "Return or a double-click pastes." after a focus-only click for 4 s, at most 3 times per Mac
  and never after a double-click paste (`Setting.clickHintShownCount`, `Setting.doubleClickPasted`).
- Delete removes the selection (or focused card) behind an in-shelf confirmation (`ShelfDeleteConfirmation`); ⌘K opens
  the focused card's context menu via `FocusedCardAnchor`; Esc unwinds one layer (prompt → Quick Look → hover card →
  selection → shelf). ⌘Y, Space and Esc each close Quick Look and leave the shelf open. ⌘K brings the focused card on screen first and clicks inside the part of it that shows.
- **The selection outlives a search, a filter and a collection switch** (`GridSelection.prune`): the bar says how many it hides, its actions and
  Delete cover them, and the question names them (`ShelfDeletion.name`: the title or what the card shows, never a covered
  clip). Show acts only on clips on the shelf. The History Lock, a cover and Esc end it.
- **Clips keep the order they were picked in** (`GridSelection.inPickOrder`), wherever they stand on the shelf: Paste One
  by One, Paste All and Copy follow it. ⌘A adds the rest in the shelf's order; a clip picked again goes last.
  iPhone and iPad keep the same order, and a finger that drags over cards picks them in the order it touched them.
  A drag of several clips carries them in that order too, whichever card it starts from.
- **A picked card shows its place, not a checkmark** (`PickBadge`), from the first pick, so the order is seen before
  anything is pasted. The numbers close up when a clip is taken out. The badge is a circle that widens with the digits.
  On a card that a picture or a color fills it has a ring, because its own green would vanish there. The ⌘1–⌘9 labels dim
  while clips are picked, so they do not compete with the place, and the shortcuts keep working. A covered card keeps its
  number: it says nothing of the content.
- **One capsule at a time under the cards (`ShelfBottomSlot`):** Undo, then a suggestion, a notice, the click hint. While
  the selection bar shows, only Undo stays, at the leading edge.
- **Three-zone Find bar** (one 28 pt row inside the 46 pt command block, moving zero cards:
  `ShelfGeometryTests.test_openingFind_movesNoCard`): scope strip left (collections, then apps), centered 320–480 pt
  field with Ask and Cancel in the middle, one-click filter chips right (including a Date chip for custom ranges beyond
  Today/Yesterday). Chosen filters appear as removable tokens inside the field.
- **Search key handling (`KeyNavCoordinator.handleSearchMode`):** bare `←`, `→`, `↑`, `↓` move between result cards;
  Return pastes (⇧Return plain text; in the floating window Return pastes in place by default, or copies when
  `pinnedWindowAutoPaste` is off); modifier arrows (`⌥`/`⌘`/`⇧`/`⌃`), Home and End edit the query caret.
- **`NoResultsAdvice`:** names active filters and offers **Clear Filters** (keeping query text); with none, in a
  collection or Pinned, names it and offers **Search All Clips**; otherwise **Clear Search**. Reachable via
  Tab/Shift-Tab.
- **Offer capsules (`ShelfBannerCapsule` / `ShelfCapsuleChrome`):** Suggestion, Undo and import offers share one 30 pt
  glass-capsule chrome matching the selection bar; system status/error banners remain full-width bands.

**Hover card (`HoverCardPanel`) & Copy Recognized Text:**
- Borderless, non-activating child `NSPanel` that never becomes key (`HoverCardHost`), positioned away from the shelf
  (above on Bottom, below on Top, 8 pt gap, clamped, card material never glass, solid under Reduce Transparency).
- Takes pointer events only when its body scrolls (> 180 pt) or when it shows its one button — **Copy Text** on a
  picture with recognized text (`HoverCardCopyButton`: label + 8 pt wash each side, 22 pt tall, no minimum width,
  tracking-area hover) — staying open for 450 ms (`DetailPopoverPolicy.grace`). Keyboard reveal times out after 30 s.
  Shows body + one `DetailFact` footer line; VoiceOver reads facts from the focused card.
- **Copy Recognized Text** (`RecognizedText.isOffered`: unlocked, uncovered, non-secret picture with a sealed text file
  or < 500-char preview; never falls back to preview on decrypt error) writes off the write gate
  (`AppState.copyRecognizedText`) so the copied text becomes its own new clip at the front while the picture stays put.

**Paste stacks, Split to Stack & Advance Key:**
- Two+ selected text/code clips offer **Paste All** (⌘P, one-line clips joined by a newline, longer ones by a blank line) and **Paste One by One** (⇧⌘P), which
  readies the next clip 300 ms after each user plain-⌘V via `StackPasteSession` (Accessibility + `usesSystemIntegrations`
  only; without Accessibility, the shelf hotkey advances). The watch ignores the ⌘V Pesto posts itself
  (`KeystrokeSynthesizer.isOwn`), and a ⌘V pressed before the next clip is ready does not move the stack on. The panel
  names a picture by its size and never shows a covered clip's text (`ShelfActions.panelLabel(of:)`).
- A single qualifying text/code clip (uncovered, ≤ 1 MB, non-pending, decrypted blob only) offers **Paste Lines One by
  One** (2+ non-blank lines) and **Paste Cells One by One** (`StackSplit`, tab-separated cells > lines). Secret parts
  stay protected and masked in the stack HUD.
- The stack panel's **Then** menu (`Setting.stackAdvanceKey`: Nothing, Tab, Return; Accessibility only) posts an
  unmodified Tab/Return from a private event source after each item except the last, waiting up to 1 s for ⌘ release
  (skipping if ⌘ stays held so ⌘Tab never triggers).

**Structured Paste As / Copy As (`JSON` and `Markdown`):**
- `StructuredPaste` gates eligibility before decryption (never hidden/secret even while shown, filtered, pending,
  covered, non-text/code, > 1 MB text or > 2 MB rich payload). Shown first in Paste As… / Copy As… only when qualifying:
  - `JSON` (replaces JSON Pretty-Print): pretty-prints non-indented JSON preserving key order and exact numbers,
    converts CSV/TSV with a non-prose header into an array of string-valued objects, or converts Markdown tables and
    structured Markdown documents to JSON (bounds: 1 MB in, 5 MB out, 200 cols).
  - `Markdown`: converts rich HTML or plain HTML code clips (parsed by `HTMLTree`, never WebKit/AppKit, so zero network
    loads; 128 KB / 96 depth / 150k nodes), RTFD or RTF (main-actor `NSAttributedString`, 32 KB) to GFM keeping only
    `http`/`https`/`mailto`/relative links.

## Consequences
- Paste latency stays ~180 ms (`make bench-latency paste`). Covered/hidden cards get zero hover card, Quick Look,
  structured transform or stack split side doors (ADR 0003).
- Tests: `PasteCoordinatorTests`, `FocusRestorationTests`, `ShelfActionsTests`, `ShelfGeometryTests`,
  `StackKeyPolicyTests`, `StackSplitTests`, `DetailPopoverPolicyTests`, `CopyRecognizedTextTests`,
  `StructuredPasteTests`, `NoResultsAdviceUITests`, `ShelfClickHintUITests`, `StackPasteTests`.

## Docs affected
`docs/guide/using-pesto.md`, `docs/guide/shortcuts.md`, `docs/copy-guide.md`, `docs/feature-reference.md`,
`docs/design/search-and-return.md`, `docs/design/website-shelf-spec.md`, `Sources/Core/Paste/CLAUDE.md`,
`Sources/Features/Overlay/CLAUDE.md`.
