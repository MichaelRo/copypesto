# 0118. The Mac Clip window is one column that edits in place, and the clip's properties live on it

Status: Accepted (owner choice on design board "Pesto Edit Clip board", 2026-12-09). Supersedes ADR 0050's Save,
Cancel and Esc-discards and ADR 0071's two panes. What may be edited, the 512 KB limit, the covers, one editor, the
History Lock and the snippet flow (ADR 0075) stand.

## Context
The iPhone and iPad detail redesign (pull request 359, whose record is still on its branch) put a title above the clip
shown as its Pesto card, chips and a note, all edited in place. The Mac's Clip window still had two panes, a grey text box and a Save bar, and Esc threw the text away while the
title, note and tags beside it saved by themselves. Color, privacy and expiry were in the card menu only. A panel of
three reviews (native craft, keyboard speed, subtraction) looked at one column against two panes and at every action a
clip offers; the owner chose one column and the panel's action rule.

## Decision
- **One column**, from the top: the title, the clip as its card (the shelf card's fill, 12 pt corners, a hairline and a
  soft shadow; its color tab and wash; its facts once in its foot with Make Snippet… or Edit as Snippet… at the right),
  a row of chips, then the note in a labeled box. The card takes the window's spare height and its text scrolls
  inside it. Default 640 × 620, minimum 480 × 400, size and place remembered.
- **No Save, Revert or Cancel.** The text saves when focus leaves it, on ⌘S (the window stays), and when the window
  closes by Esc, ⌘W, ⌘Return or its close button. A blank text puts the stored text back. A refusal (size, the lock, a
  failed save) keeps the window open with the reason; Esc again closes it and drops the draft. A draft is written only
  over the content it started from (`TextEditPolicy.mayWrite`): if the clip changed meanwhile, it is not saved and the
  window says so. ⌘Z on the shelf takes a save back, as before. The ring of the card turns the accent while its text
  has focus.
- **Focus:** Show Details (⌘I) opens with nothing focused, so a keystroke meant for the shelf never edits the clip;
  Edit Text… focuses the text. Esc steps back one level: marked text, the snippet editor, the window. A tag still
  being typed is added as the window closes, like every other edit.
- **Properties on the screen, verbs in menus.** The chips, in order: Pinned, the collection, Color (a dot that opens the
  ten colors and Remove Color), Expires (only while an expiry is set), Sensitive or Secret (only while the clip is
  covered or hidden), the tags, and a "+ Tag" field. The window's ••• button sets what has no chip yet: Set Expiry,
  Mark as Sensitive and Treat as Secret. Paste, copy, transforms, AI and delete stay in the card's menu on the shelf.
- **Privacy keeps its rules** (ADRs 0003, 0090, 0093): a hidden secret's chip offers Not a Secret only where
  `SecretChoice` allows it, after Touch ID; Show stays on the card; under a screen-share cover the whole window is
  covered.
- **The Icon row of the card menu goes**: its picker could never open.
- **iPhone and iPad** take the same Color, Expires and Sensitive/Secret chips on that redesigned detail, in a pull
  request of their own. Pin stays in More there.

## Consequences
- `TextEditPolicyTests` pins the leave and revision rules; `TextEditWindowControllerTests`, `TextEditSaveTests`,
  `ClipInspectorSnapshotTests` and `EditTextUITests` pin the window.
- Esc changed meaning: it now keeps an edit. The shelf's Undo is the way back.
- Expiry rules still differ: iOS refuses an expiry on a sensitive clip, the Mac does not. One rule in Core is a
  follow-up.

## Docs affected
`README.md`, `docs/guide/using-pesto.md`, `docs/guide/shortcuts.md`, `docs/feature-reference.md`,
`decisions/README.md`, `Sources/Features/Overlay/CLAUDE.md`, `docs/pictures.md`.
