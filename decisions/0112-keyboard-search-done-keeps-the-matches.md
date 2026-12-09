# 0112. The keyboard's Done keeps a search's matches on the shelf, under a chip that names the search

Status: Accepted (owner request, 2026-12-09). Supersedes "gone when the page closes" in ADR 0063's Decision; the rest
of ADR 0063 stands.

## Context
ADR 0063 dropped the query whenever the search page closed, Done included. After typing a search a person wants to
pick from the matches with the full shelf in view, but Done threw the search away and showed the first chip's clips.
iOS's own searches (Mail, Settings, Files) keep their results when the keyboard goes down. The Mac's shelf keeps its
filter until Escape.

## Decision
- **Done with a search** (a query holding a letter or digit, `KeyboardQuery.search`) closes the page and leaves its
  matches on the shelf at the shelf's own height (`KeyboardModel.finishSearch`, `shelfFilter`). Done with an empty
  query leaves the shelf as it was.
- **A term chip** leads the chip row, selected, with the search's words and a magnifying glass. A tap opens the page
  again with the words in the field (`reopenSearch`). Its clear button, or any other chip, shows that chip's clips again.
- **The filter goes** when the keyboard hides (`closeSearch` from `viewDidDisappear`) and when a clip is picked from the
  search page itself. A clip picked from the filtered shelf keeps it, so a person who stays in Pesto can pick
  another match.
- No match shows "No clips match." in place of the row.
- What is kept is the trimmed search, in memory only, as before. The letters still type only into Pesto's own field.

## Consequences
- `KeyboardSearchTests` pins Done, empty Done, the chip's reopen and clear, and hiding.
  `KeyboardRenderingTests` draws the filtered shelf light and dark.
- The field's caret now sits on the last character (the stack's 6-point gap read as a trailing space) and blinks
  from each keystroke (`KeyboardSearchCaret`).

## Docs affected
`docs/guide/iphone-and-ipad.md`, `decisions/README.md`, `Sources/Mobile/CLAUDE.md`.
