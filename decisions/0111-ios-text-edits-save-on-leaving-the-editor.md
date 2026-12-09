# 0111. On iPhone and iPad a text edit saves when you leave the editor, and Undo takes it back

Status: Accepted (owner request, 2026-12-09). Supersedes the iOS Save and Cancel line of ADR 0048's Consequences.

## Context
ADR 0048 gave the iOS detail an editor with Cancel and Save under the text. The phone's sheet also has Done in its
toolbar. Testing on 2026-12-08 showed two problems. A person saw two ways out and was not sure which one keeps the text.
And Done closed the sheet with `openClipID = nil`, which ended the editor and dropped an unsaved draft without a word,
while the title, note and tags in the same sheet were saved on close (`ClipDetailFields`). The same draft was dropped by
a swipe down or by opening another clip on iPad.

## Decision
- The editor has no Save or Cancel. Leaving it saves a changed draft through `MobileAppState.editText` (Core's
  `updateText`, ADR 0048): focus moving away, Done, a swipe down, another clip opening (`LibraryModel.finishTextEdit`,
  wired by `MobileAppState.connectTextEdits`). An unchanged draft saves nothing.
- The existing Undo banner ("Changed the text", ADR 0008) is the way back, as after any other edit.
- A draft is written only over the text it started from. If sync changed the clip meanwhile, the draft is not saved and
  the person is told, so a change from another device is never overwritten unseen.
- The History Lock drops a draft instead of saving it (`closeEverything`), as it closes everything else.
- An empty draft is refused as before ("A clip can't be empty."), and the clip keeps its text.

## Consequences
- One exit, the same as every other field in the detail. `MobileTextEditTests` pins closing, finishing in place, the
  lock and the sync race. The iPhone and iPad UI tests save by Done and by opening another clip.
- A slip is one Undo away while the banner shows. The Mac's ⌘Z behavior is unchanged.

## Docs affected
`docs/design/ios-library.md`, `decisions/README.md`, `docs/guide/iphone-and-ipad.md`.
