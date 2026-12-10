# 0119. A snippet is edited in the clip's own layout and saves in place

Status: Accepted (owner choice on the "Pesto Snippet Editor guide" board, 2026-12-10: Make Question with no mode,
quiet save when the last placeholder goes, no preview).
Supersedes ADR 0075's Mac editor line ("Make Snippet… swaps the text for the snippet editor … the Settings one") and
its iPhone line ("Make Snippet… opens the snippet editor"). ADR 0075's conversion, its one Undo and who is offered it
stand, as do ADR 0117's iOS detail and ADR 0118's Clip window, which this follows.

## Context
ADRs 0117 and 0118 turned the clip editors into one column on both platforms: the title, the clip as its card, chips
and a note, with edits saved in place and no Save bar. The snippet editor stayed as it was. On the Mac it is a
Settings-style form that replaces the whole Clip window during Make Snippet… and closes the window after a save. On
the iPhone it is a sheet with Cancel and Save. Both carry a Name field that repeats the clip's title and a "Pastes as"
preview of text the card already shows. An expert review recommended the clip layout for snippets too, and the owner
agreed. A panel of three reviews (native craft, keyboard speed, subtraction) then settled the preview, what happens
when the last placeholder goes, how a clip becomes a snippet and the Settings entry point (board, "Council").

## Decision
- **One layout.** A snippet opens like any clip: the title (the snippet's name, saved as a title is), the card, the
  chips, the note. The editor's own Name field and the "Pastes as" (iOS "Copies as") preview and caption go, with
  nothing on demand in their place. The card covers what the preview showed: optional sections draw dimmed and
  `{{cursor}}` shows as a caret mark.
- **The card is the snippet's text.** Its tokens are highlighted as they are typed (`SnippetBodyEditor` on the Mac, a
  `UITextView` with the same highlighting on iOS, so iOS 18 shows it too). The card's foot gets **Insert ▾**
  (Question…, and Fill from Mac… or Automatic Fill…) where Make Snippet… sits for a plain clip.
- **"When you paste" (iOS "When you copy")** sits under the card while the text has a question or a fill, and
  nowhere otherwise. It lists the questions as today (`SnippetQuestionRows`, `MobileSnippetQuestionList`). On the
  Mac, Suggest Names is in its header. The text and this section count as one place: moving between them saves
  nothing, leaving both saves.
- **An existing snippet saves in place** at the moments a clip does (ADR 0118: focus leaving, the window losing key,
  ⌘S, the window closing, quitting; ADR 0111/0117 on iOS). Before it is written, `{name}` becomes a question
  (`FillInParser.convertingAllVariables`). The write is `updateText(id:text:ifStillAt:)`: one Undo, never over a
  change that arrived meanwhile. A save never closes the window.
- **Removing the last placeholder is an edit, not an error.** The text saves; with no placeholder left the clip is a
  plain pinned clip (it keeps its shortcut and leaves Snippets), and a quiet line under the card (iOS: the Undo
  banner) says "No longer a snippet" with Undo. There is no stored snippet flag: being a snippet stays derived from
  the text (`isTemplate`). A refusal on a save the person did not ask for would punish deleting `{{date}}` to retype
  it.
- **`updateSnippet` goes.** Every edit of an existing snippet runs through the revised text write, which checks the
  revision. A snippet keeps its kind: a template whose text reads as a link or a color stays text (`updateText` keeps
  a pinned template text or code).
- **A clip becomes a snippet by Make Question, with no mode.** Selecting the part that changes and choosing Make
  Question (the text's context menu, the iOS edit menu, Insert ▾, and ⌥⌘/ on the Mac: the "?" key, used by neither
  macOS nor a text view; ⌘E and ⇧⌘Q are taken) turns it into a question. The selected words become its starting
  value, never its name. It is named by Apple's on-device model when it is available (`QuestionNaming`, waited for at
  most two seconds so Make Question stays one write), otherwise by the kind of value selected (date, email, phone,
  link, amount, number), otherwise *question*; a name the text already asks is numbered, so two questions never merge.
  The name is selected to retype. There is no setting to turn the model off. On a plain clip, the foot's **Make
  Snippet…** does the same on the selection or at the caret. Either way the clip is pinned and becomes a snippet through `convertToSnippet(id:title:text:ifStillAt:)` with
  the window's title, as one Undo that also takes back what was typed just before. There is no Cancel or ⌘Return:
  ⌘Z and the Undo banner back it out. A snippet suggested from look-alike clips opens with its fill-ins already in
  (`TemplateInferrer`, as today). Pesto does not underline candidate dates, numbers or names.
- **A save that turns the text into a secret** takes it out of the window, as Treat as Secret does (ADR 0118). Make
  Snippet refuses a secret as before.
- **Too large refuses in place.** A text over 512 KB (`ClipSizePolicy.TooLarge`) keeps the draft and shows the reason,
  like any refusal. A snippet already over `TextEditPolicy.maxEditableBytes` is shown, not edited, as a clip is.
- **New Snippet keeps a sheet** (iOS) and the Settings inline editor (Mac), because there is no clip yet. It uses the
  same pieces in the same order: a title field drawn like the window's title, the card with Insert ▾ and the questions
  section. The starters and "Also paste it with ⌃n" follow. Those two are offered only here. Its Save becomes **Add
  Snippet**.
- **Settings → Snippets → Edit…** opens the snippet's Clip window in front of Settings, which stays open. Its row
  follows the snippet as it changes, Settings never takes key while the Clip window is editing, and closing the Clip
  window puts focus back on the row. On iOS the Edit Snippet… button and menu item go, because the card is the
  editor.

## Consequences
- One way to edit a snippet's text on each platform, and it is the way a clip is edited. Nothing new to learn.
- Option A, the Make Snippet state with Cancel and Make Snippet in a row under the card, was drawn and set aside: it
  kept a mode and its own Undo rule for a step Undo already covers. A "Try It" that runs the fill sheet was set aside
  too; it can come back if people ask for it.
- Esc no longer cancels a snippet edit. The shelf's Undo (Mac) and the Undo banner (iOS) take a save back.
- `SnippetEditorView` and `MobileSnippetEditorView` shrink to New Snippet. `SnippetEditorDraft.clipID` and the
  `.edit`/`.convert` editor targets go.
- Tests: `SnippetStorageTests` and `SnippetConversionTests` (revision, kind kept, one Undo), `TextEditModelTests`
  (leave rules, refusals, Make Question keeps the window, no longer a snippet), `ClipInspectorSnapshotTests` (snippet,
  Make Question, no longer a snippet, light and dark), `ClipWindowUITests`, `ClipDetailEditingTests`, `MobileTextEditTests`,
  `LibraryEditingUITests`. iOS 18 highlighting gets a simulator check by hand.

## Docs affected
`README.md`, `docs/guide/using-pesto.md`, `docs/guide/iphone-and-ipad.md`, `docs/guide/shortcuts.md`,
`docs/feature-reference.md`, `docs/design/ios-library.md`, `docs/pictures.md`, `decisions/README.md`,
`Sources/Features/Overlay/CLAUDE.md` (Clip window paragraph), `Sources/Mobile/CLAUDE.md` (snippet editor line).
