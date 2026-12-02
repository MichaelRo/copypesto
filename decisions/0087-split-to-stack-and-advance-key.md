# 0087. One clip split into a stack, and a key pressed after each clip

Status: Accepted; extends the paste stack in ADR 0009.

## Context

A paste stack (ADR 0009) pastes several clips one by one, one for each ⌘V. People filling a form or a sheet often
hold the values in one clip: lines of a list, or a range copied from a spreadsheet. They also have to press Tab or
Return between pastes to reach the next field.

## Decision

- A text or code clip's menu offers *Paste Lines One by One* when it has two non-blank lines or more, and *Paste
  Cells One by One* when its tab-separated cells, read row by row, outnumber its lines (`StackSplit`). Blank parts are
  dropped. The offer is judged on the preview; the stack is made from the whole decrypted clip, never the preview. A
  clip whose saved data will not open makes no stack. A filtered or pending clip, a clip over 1 MB and a card covered
  for a screen share offer neither.
- A secret's parts stay secrets: each part is protected (`.currentHostOnly`, concealed, cleared after 30 seconds like
  every pasted secret) and the stack's panel shows a mask, never the part. The panel now shows a stacked secret
  clip's mask too; before, it showed the clip's text.
- The stack's panel has a *Then* menu: Nothing (the default, shown as "Then: —"), Tab or Return, kept in `Setting.stackAdvanceKey`. It
  appears only when the person's own ⌘V pastes, which needs Accessibility. After each clip but the last, Pesto
  presses that key in the frontmost app. It waits until ⌘ is released, at most 1 second, so the key never arrives as
  ⌘Tab or ⌘Return; if ⌘ is still held, nothing is pressed. The key is posted from a private event source with no
  modifier, before the next clip is written.
- Two ⌘Vs with ⌘ held go to the same field, followed by one key: a newer paste cancels the key still waiting. Pressing
  it while ⌘ is down would be worse (⌘Tab switches apps), so the guide asks people to let go of ⌘ between clips.
- Nothing is pressed after the last clip, so a Return cannot send a form or a message the person is not done with.

## Consequences

Form filling from a list or a spreadsheet range takes one ⌘V per field. Pesto now posts Tab or Return into another
app, which a person turns on per Mac. The menu's behavior in the non-activating panel and the key's timing in real
apps need a hand check (`docs/testing.md`). A hyphen or a value that spans lines is split like any other line.

## Docs affected

- `README.md`
- `docs/feature-reference.md`
- `docs/guide/using-pesto.md`
- `docs/guide/privacy-and-security.md`
- `docs/testing.md`
- `Sources/Core/Paste/CLAUDE.md`
