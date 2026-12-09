# 0114. The keyboard's search page keeps the keyboard's height, with a field drawn like the system's

Status: Accepted (owner choice, 2026-12-09). Supersedes "The keyboard is 40 points taller while it is open" and the
search field's look in ADR 0063's Decision; the rest of ADR 0063 stands.

## Context
The search page made the keyboard taller than the size chosen in Pesto's keyboard settings, so the app behind it
jumped each time search opened and closed. Its field, a bordered capsule in the theme's accent, did not look like
the search fields on the system keyboard. The owner saw three field styles and two ways
to fit the matches, in light and dark, and picked a capsule drawn like a key with matches that adapt to the room.

## Decision
- **One height.** The search page is the height of the shelf at the chosen size (Small, Medium, Large or System), on
  iPhone and iPad, upright and sideways (`KeyboardLayout.totalHeight`). Only the snippet fill page, with its own
  field and answer list, is taller.
- **The keys take the rest** (`KeyboardSearchLayout.fitting`). The three letter rows and the bottom row share what the
  field and the matches leave. They are never taller than the system keyboard's keys: 42 points on iPhone, 34
  sideways, 52 on iPad. On Small and sideways they are shorter, about 25 points on Small.
- **The matches adapt.** Pesto cards show under the field where they fit beside keys of at least 38 points (Large on
  iPhone). A strip of pills shows where it fits beside keys of at least 40 (Medium on iPhone, Large and System on
  iPad). Elsewhere the pills share the field's row, as the system's suggestions share the predictive bar. A pill looks
  like a letter key and holds the clip's first line or a picture's thumbnail. It does what a card does.
- **The field** is a capsule with a letter key's fill and shadow, a magnifying glass and the placeholder. The caret
  blinks in the theme's accent right after the last letter. No border.
- **The bottom row** matches the shelf's: the same keys in the same places and widths, with Done where the shelf has
  Return.

## Consequences
- `KeyboardSearchMetricsTests` checks that the height is the chosen size's at every size and geometry, that the page
  fits it, and which matches show where. `KeyboardRenderingTests` draws the page at every size on iPhone and iPad,
  light and dark.
- Keys on the Small size are short. A person who searches often can choose a larger size.

## Docs affected
`docs/guide/iphone-and-ipad.md`, `decisions/README.md`, `Sources/Mobile/CLAUDE.md`.
