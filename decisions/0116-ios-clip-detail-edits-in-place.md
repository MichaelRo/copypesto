# 0116. The iPhone and iPad detail names the clip above its card and edits everything in place

Status: Accepted (owner choice, 2026-12-09). Supersedes ADR 0111's editor entered by Edit Text; its saving on leaving,
Undo, the revision check and the History Lock stand.

## Context
Testing ADR 0111 on an iPhone showed three problems. The Title field sat under the clip's content, although a title
names the clip. Tapping Title while editing the text closed the editor and put back Edit Text and the static text. That
mode switch made sense when a Save button ended the edit, but not after edits started saving by themselves. And the
title, note and tags sat in one grey box that looked like neither the library's cards nor native iOS.

Three directions were drawn in light and dark on an iPhone sheet and an iPad inspector: the clip as a Pesto card, iOS
grouped sections, and a borderless page like Notes. A board of three reviews (native craft, everyday speed,
subtraction) ranked the card first. The owner chose the card, with the foot of the card carrying the facts.

## Decision
- From the top: the title (`.title2` bold, placeholder "Title"), the clip as a Pesto card, a row of chips (the
  collection, the tags, "+ Tag"), the note in a labeled box, then Similar Clips (`ClipDetailLayout`).
- The card is the grid's card: the theme's card fill, 12 pt continuous corners, a hairline and a soft shadow. Its foot
  holds the facts once (the app's icon and name, when it was copied, its size; `ClipDetailFoot`). The collection is
  left to its chip, and the separate facts line is gone.
- A text, code, link or color clip is typed into on the card (`ClipTextEditor`, `DetailTextMode.inPlace`). There is no
  Edit Text button and no mode: focus moving to the title, the note or a tag saves the text and the card stays
  editable. The card's ring turns the accent while its text has focus, the only sign of editing. Opening a clip never
  raises the keyboard.
- A draft starts only once the text changes, over the revision it was shown at (`LibraryModel.type`). It is saved as
  ADR 0111 says: on leaving, with Undo, never over a clip that changed elsewhere, and dropped by the History Lock.
- A text over `DetailText.characterLimit` still shows its beginning, and Edit Text opens a scrolling editor for the
  whole (`DetailTextMode.onRequest`), so a very long clip opens as fast as before.
- Tags are chips: "+ Tag" opens a small field (a `#` typed is dropped, a tag is kept once), and a tag's menu has Remove
  Tag. A snippet keeps Edit Snippet…; a picture, a file or a covered clip is only shown, and a hidden clip is typed
  into only while shown.

## Consequences
- One way to edit every field, the same on iPhone and iPad. `ClipDetailEditingTests` pins the order, the modes, the
  lazy draft, focus moving to the title and the tag rules; `MobileTextEditTests` keeps ADR 0111's saving.
- The macOS Edit Clip window is unchanged; a matching pass there is a separate piece of work.

## Docs affected
`docs/design/ios-library.md`, `docs/guide/iphone-and-ipad.md`, `decisions/README.md`, `docs/pictures.md`.
