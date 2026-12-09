# 0119. A snippet is edited in the clip's own layout and saves in place

Status: Proposed (planning session, 2026-12-10; for the owner's approval on the "Pesto Snippet Editor guide" board).
Supersedes ADR 0075's Mac editor line ("Make Snippet… swaps the text for the snippet editor … the Settings one") and
its iPhone line ("Make Snippet… opens the snippet editor"). ADR 0075's conversion, its one Undo and who is offered it
stand, as do ADR 0117's iOS detail and ADR 0118's Clip window, which this follows.

## Context
ADRs 0117 and 0118 turned the clip editors into one column on both platforms: the title, the clip as its card, chips
and a note, with edits saved in place and no Save bar. The snippet editor stayed as it was. On the Mac it is a
Settings-style form that replaces the whole Clip window during Make Snippet… and closes the window after a save. On
the iPhone it is a sheet with Cancel and Save. Both carry a Name field that repeats the clip's title and a "Pastes as"
preview of text the card already shows. An expert review recommended the clip layout for snippets too, and the owner
agreed.

## Decision
- **One layout.** A snippet opens like any clip: the title (the snippet's name, saved as a title is), the card, the
  chips, the note. The editor's own Name field and the "Pastes as" (iOS "Copies as") preview and caption go.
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
  change that arrived meanwhile. A text left with no placeholder is refused with "Add a placeholder, such as {{date}},
  to make a snippet." (the last-placeholder guard added after ADR 0118). The window or detail stays open with the draft, so
  the person can add one or press Esc again to drop it. A save never closes the window.
- **`updateSnippet` goes.** Every edit of an existing snippet runs through the revised text write, which checks the
  revision. A snippet keeps its kind: a template whose text reads as a link or a color stays text (`updateText` keeps
  a pinned template text or code).
- **Make Snippet… is a state of the same card**, not another view. The text stays where it is, and
  highlighting and Insert ▾ appear. The questions section appears once there is something to ask. The foot shows
  **Cancel** (Esc) and **Make Snippet** (⌘Return). Entering the state saves nothing. Make Snippet commits through
  `convertToSnippet(id:title:text:ifStillAt:)` with the window's title, as one Undo that also takes back what was typed
  just before. The window or detail stays open on the new snippet. Cancel goes back to the plain text as it was
  typed.
- **A save that turns the text into a secret** takes it out of the window, as Treat as Secret does (ADR 0118). Make
  Snippet refuses a secret as before.
- **Too large refuses in place.** A text over 512 KB (`ClipSizePolicy.TooLarge`) keeps the draft and shows the reason,
  like any refusal. A snippet already over `TextEditPolicy.maxEditableBytes` is shown, not edited, as a clip is.
- **New Snippet keeps a sheet** (iOS) and the Settings inline editor (Mac), because there is no clip yet. It uses the
  same pieces in the same order: a title field drawn like the window's title, the card with Insert ▾ and the questions
  section. The starters and "Also paste it with ⌃n" follow. Those two are offered only here. Its Save becomes **Add
  Snippet**.
- **Settings → Snippets → Edit…** opens the snippet's Clip window instead of the inline editor. On iOS the Edit
  Snippet… button and menu item go, because the card is the editor.

## Consequences
- One way to edit a snippet's text on each platform, and it is the way a clip is edited. Nothing new to learn.
- Esc no longer cancels a snippet edit. The shelf's Undo (Mac) and the Undo banner (iOS) take a save back.
- `SnippetEditorView` and `MobileSnippetEditorView` shrink to New Snippet. `SnippetEditorDraft.clipID` and the
  `.edit`/`.convert` editor targets go.
- Tests: `SnippetStorageTests` and `SnippetConversionTests` (revision, kind kept, one Undo), `TextEditModelTests`
  (modes, leave rules, refusals, Make Snippet keeps the window), `ClipInspectorSnapshotTests` (snippet, Make Snippet,
  refused, light and dark), `ClipWindowUITests`, `ClipDetailEditingTests`, `MobileTextEditTests`,
  `LibraryEditingUITests`. iOS 18 highlighting gets a simulator check by hand.

## Docs affected
`README.md`, `docs/guide/using-pesto.md`, `docs/guide/iphone-and-ipad.md`, `docs/guide/shortcuts.md`,
`docs/feature-reference.md`, `docs/design/ios-library.md`, `docs/pictures.md`, `decisions/README.md`,
`Sources/Features/Overlay/CLAUDE.md` (Clip window paragraph), `Sources/Mobile/CLAUDE.md` (snippet editor line).
