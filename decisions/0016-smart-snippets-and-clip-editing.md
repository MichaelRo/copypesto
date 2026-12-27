# 0016. Smart snippets expand fill-in questions at paste time, and clips and snippets edit in place in one layout on Mac and iOS

Status: Accepted

## Context
A snippet in Pesto is simply a pinned text/code clip containing `{{placeholder}}` tokens (`ClipboardItem.isTemplate`,
no separate model). People need interactive fill-in fields at paste time, local discovery of repetitive near-twin
clips without cloud AI or keylogging, and a single, calm in-place editor on both Mac and iOS that works identically for
plain clips and snippets without Save/Cancel friction or lost edits.

## Decision
**Fill-in syntax, prompt & remembered values (`FillInParser`, `TemplateExpander`).**
- Tokens: `{{input:Label default="…" multiline}}`, `{{choice:Label options="A|B|C"}}`,
  `{{optional:Label}}text{{/optional}}`, `{{app}}` (target app from `FocusRestoration`), plus date/time/clipboard/cursor
  tokens. Duplicate labels ask once; unknown tokens paste as typed; only pinned snippets expand. Raycast and
  TextExpander imports convert their fill-in tokens into this syntax (ADR 0011).
- **Prompt panel (Mac):** borderless `.nonactivatingPanel` hosting `SafeHostingView` that becomes key for typing without
  activating Pesto; Return pastes (⌘Return in multiline), Esc cancels. Owned by `runPasteTask` (canceled on sleep,
  lock or newer paste; works from `⌃1`–`⌃9` hotkeys too). Stacks prompt for all snippet fields up front.
- **A card shows names, not tokens (`SnippetCardText`):** a question by its label, a choice by its options ("Friday or
  Saturday"), a fill by a plain word, on every card, keyboard key and widget tile and in what VoiceOver reads. Display
  only: the editor, search and the paste keep the tokens, and an unknown token is shown as typed because it pastes so.
- **Remembered values:** last-typed non-sensitive values save inside the snippet's sealed `ItemMetadata` (ADR 0002),
  wiped with history/clear/delete and toggleable in Settings → Snippets. Anything `SensitiveContentDetector` flags is
  never remembered.
- **Settings → Snippets order:** Your snippets, Starters, From your clips, **Placeholders you can use** (always visible,
  linking to `copypesto.net/docs/settings/#snippets`), Remember fill-in values, Suggestion statistics.

**Local similarity signatures & snippet suggestions (`TextSignature`, `TemplateInferrer`).**
- Eligible non-secret, non-expiring text/code clips (40–2,000 chars) compute a ~256-byte MinHash word-shingle signature
  after the card appears, sealed in `ItemMetadata.signature` (ADR 0002; omitted from backups, rebuilt by idle backfill).
  Loaded into an in-memory LSH index (~2.2 MB at 5,000 clips, ~3.5 µs lookup, wiped on clear/lock).
- When ≥ 3 near-twin clips span ≥ 2 days, `ShelfSuggestionPolicy` suggests a snippet with inferred placeholders; exact
  repeats pasted on ≥ 3 distinct days in 30 days suggest a shortcut (ADR 0014). **Suggest Names** optionally asks
  Apple's on-device model on explicit click only (never automatic, never for secrets; ADR 0005).

**In-place clip editing (`StorageService.updateText(id:text:ifStillAt:)`).**
- Applies to judged text, code, link and color clips ≤ 512 KB (`TextEditPolicy.maxEditableBytes`), never covered cards,
  and hidden secrets only while shown. Re-seals blob/preview under the clip's id (dropping rich flavors and old link
  previews), re-classifies kind/language (pinned templates stay text/code), re-runs secret scan (turning a clip into a
  secret removes text from the window), recomputes search vector and signature, and keeps title, note, tags,
  collection, pin, shortcut, `copiedAt` and `timestamp` (an edit is not a use, ADR 0007).
- **Duplicate text allowed:** an edit may produce text another clip already holds; both clips stay on every device.
  Fresh copies and new snippets move/pin the most recently used copy (`StorageService.holding(_:)`). Sync matches by id
  first and replaces text in place (`StorageService.replaceText`); deletions omit `plainHash` while another clip still
  holds the text (ADRs 0008, 0017).
- **Optimistic revision guard (`TextEditPolicy.mayWrite`):** drafts write only against the revision they opened on,
  refusing stale/deleted clips rather than silently overwriting a concurrent sync or edit. Blank drafts restore stored
  text; refusals keep the window open with a second Esc/close discarding safely.
- **No Save/Cancel mode:** saves in place on focus leaving, window losing key, `⌘S`, close (`Esc`/`⌘W`/`⌘Return`) or
  quit on Mac, and on leaving the editor/view on iOS — always as one Undo entry (`ClipReplacement`), never triggering
  Touch ID on passive blur.

**One unified Clip / Snippet layout on Mac and iOS.**
- **One column, top to bottom:** editable Title, the clip drawn as its Pesto card (live token highlighting via
  `SnippetBodyEditor` / `UITextView`, optional sections dimmed, `{{cursor}}` caret mark; non-editable pictures up to
  1,024 px and file Quick Look previews), property chips (Pinned on Mac, Collection, Color, Shortcut if set, Expires if
  set — allowed on secrets/sensitive clips on both platforms, Sensitive/Secret if applicable, Tags + `+ Tag`), "When you
  paste / copy" questions list (visible only when placeholders exist), and Note. On Mac, `•••` sets properties that
  don't yet have a chip; Settings → Snippets → Edit… opens the Clip window in front of Settings.
- **In-place snippet conversion (`StorageService.convertToSnippet`):** selecting text and choosing **Make Question**
  (`⌥⌘/` on Mac, context/edit menu, or `Insert ▾`; or foot **Make Snippet…** on plain clips) turns the selected words
  into a fill-in's starting value, names it via on-device `QuestionNaming` (≤ 2 s timeout, else heuristic kind/number),
  pins the same clip, and converts in one Undo without duplicating the row. Secrets are never convertible
  (`TextEditPolicy.offersMakeSnippet`).
- **Removing the last placeholder is an edit, not an error:** the clip saves cleanly as a plain pinned clip (keeping its
  shortcut, leaving Snippets) with a quiet "No longer a snippet" Undo line/banner.
- **New Snippet** keeps a sheet (iOS) / inline editor (Mac) using the same layout plus Starters and optional `⌃N` slot.

## Consequences
- One consistent editing model for clips and snippets across Mac and iOS, with zero duplicate rows on sync when
  converting a clip to a snippet.
- Esc keeps edits (Undo backs them out); removing the last placeholder cleanly converts a snippet back to a pinned clip.
- Tests: `FillInSnippetTests`, `TemplateExpanderTests`, `SimilarityPerformanceTests`, `ClipTextEditTests`,
  `DuplicateTextTests`, `TextEditPolicyTests`, `TextEditModelTests`, `SnippetStorageTests`, `SnippetConversionTests`,
  `ClipDetailEditingTests`, `ClipPropertyChipsTests`, `MobileTextEditTests`, `ClipInspectorSnapshotTests`,
  `ClipWindowUITests`, `SnippetsPaneOrderTests`.

## Docs affected
`README.md`, `docs/guide/using-pesto.md`, `docs/guide/settings.md`, `docs/guide/shortcuts.md`,
`docs/guide/iphone-and-ipad.md`, `docs/feature-reference.md`, `docs/design/snippets-and-suggestions.md`,
`docs/design/ios-library.md`, `Sources/Features/Overlay/CLAUDE.md`, `Sources/Mobile/CLAUDE.md`.
