# 0118. The Mac Clip window is one column that edits in place, and the clip's properties live on it

Status: Accepted (owner choice on design board "Pesto Edit Clip board", 2026-12-09). Supersedes ADR 0050's Save,
Cancel and Esc-discards and ADR 0071's two panes. What may be edited, the 512 KB limit, the covers, one editor, the
History Lock and the snippet flow (ADR 0075) stand.

## Context
The iPhone and iPad detail redesign (ADR 0117) put a title above the clip shown as its Pesto card, chips and a note,
all edited in place. The Mac's Clip window still had two panes, a grey text box and a Save bar, and Esc threw the text
away while the title, note and tags beside it saved by themselves. Color, privacy and expiry were in the card menu only. A panel of
three reviews (native craft, keyboard speed, subtraction) looked at one column against two panes and at every action a
clip offers; the owner chose one column and the panel's action rule.

## Decision
- **One column**, from the top: the title, the clip as its card (the shelf card's fill, 12 pt corners, a hairline and a
  soft shadow; its color tab and wash; its facts once in its foot with Make Snippet… or Edit as Snippet… at the right),
  a row of chips, then the note in a labeled box. The card takes the window's spare height and its text scrolls
  inside it. Default 640 × 620, minimum 480 × 400, size and place remembered.
- **No Save, Revert or Cancel.** The text saves when focus leaves it, when the window stops being key, on ⌘S (the
  window stays), when the window closes by Esc, ⌘W, ⌘Return or its close button, and before Pesto quits. A blank text
  puts the stored text back. A refusal (size, the lock, a failed save) keeps the window open with the reason; Esc, ⌘W
  or the close button again closes it and drops the draft, so a refusal is never a dead end. A draft is written only
  over the content it started from (`TextEditPolicy.mayWrite`). The storage actor checks, writes and reads the next
  revision in one turn. If the clip changed meanwhile, or was deleted, nothing is saved and the window says which.
  A save the person did not ask for (focus moving on, the window losing key) never raises Touch ID. Once the History
  Lock's interval has passed, it waits; ⌘S or closing the window asks. ⌘Z on the shelf takes a save back, as before. The ring of the card turns the accent while its text
  has focus.
- **Focus:** Show Details (⌘I) opens with nothing focused, so a keystroke meant for the shelf never edits the clip;
  Edit Text… focuses the text. Esc steps back one level: marked text, the snippet editor, the window. The close button
  in the snippet editor leaves the snippet draft and keeps the text typed before it. A tag still
  being typed is added as the window closes, like every other edit.
- **Properties on the screen, verbs in menus.** The chips, in order: Pinned, the collection, Color (a dot that opens the
  ten colors and Remove Color), the paste shortcut (⌃1 to ⌃9, only while one is set), Expires (only while an expiry is set), Sensitive or Secret (only while the clip is
  covered or hidden; the chip and its menu ask the same question), the tags, and a "+ Tag" field. The window's •••
  button sets only what has no chip yet: Paste Shortcut, Set Expiry, Mark as Sensitive and Treat as Secret; each way back is on the
  chip. Paste, copy, transforms, AI and delete stay in the card's menu on the shelf.
- **Privacy keeps its rules** (ADRs 0003, 0090, 0093): a hidden secret's chip offers Not a Secret only where
  `SecretChoice` allows it, after Touch ID in the system's dialog (the window sits above the shelf, where the shelf would
  draw it), with any refusal shown in the window. Treat as Secret saves what was typed and then takes the text out of
  the window; Not a Secret brings it back. Show stays on the card; under a screen-share cover the whole window is
  covered.
- **The Icon row of the card menu goes**: its picker could never open.
- **iPhone and iPad** take the same Color, Expires and Sensitive/Secret chips on that redesigned detail, in a pull
  request of their own. Pin stays in More there.

## Consequences
- `TextEditPolicyTests` and `ClipTextEditTests` pin the leave and revision rules; `TextEditModelTests`,
  `TextEditWindowControllerTests`, `TextEditSaveTests`, `ClipInspectorSnapshotTests` and `EditTextUITests` pin the
  window.
- Tab in the text types a tab, as in every Mac text view; ⌃Tab moves on to the chips.
- Esc changed meaning: it now keeps an edit. The shelf's Undo is the way back.
- Expiry rules match: iOS sets an expiry on a secret or sensitive clip, as the Mac does (see iPhone and iPad below).

## iPhone and iPad
- The detail's chip row (`ClipPropertyChipRow`, decided by `ClipPropertyChips`) follows the collection: Color (the
  mark's dot, or "Color"; its menu is the card menu's ten colors and Remove Color), Expires (only while an expiry is
  set; "Expires in 1 day" or "Burn After Paste"), and Sensitive or Secret (only while the clip is covered or hidden;
  Secret wins). The detail card shows the mark's tab and wash, as the library's card does.
- A chip's menu offers only what the card menu would: Mark as Not Sensitive once the clip is shown, Not a Secret where
  `SecretChoice` allows it and the device can authenticate (Face ID or the passcode). A chip with nothing to offer is
  an outline with no fill.
- A secret or sensitive clip takes an expiry, as on the Mac (owner choice, 2026-12-10). `canSetTimedExpiry` refuses
  only a clip already gone and Burn After Paste. iOS does not offer Burn After Paste, so it never changes one.
- Setting an expiry, Mark as Sensitive and Treat as Secret stay in the card menu and the detail's More menu.
  `ClipPropertyChipsTests` and `MobileRetentionTests` pin them.

## Docs affected
`README.md`, `docs/guide/using-pesto.md`, `docs/guide/shortcuts.md`, `docs/feature-reference.md`,
`decisions/README.md`, `Sources/Features/Overlay/CLAUDE.md`, `docs/guide/iphone-and-ipad.md`,
`docs/design/ios-library.md`.
