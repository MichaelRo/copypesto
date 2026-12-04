# 0094. A person's title sits above the page title, and a secret's title is shown

Status: Accepted (owner, design board, 2026-12-03)

Amends ADR 0003 (what a cover hides), ADR 0028 (what a covered card draws) and ADR 0044 (the foot line's title). The rest
of each stands.

## Context
- A title the person gave a link replaced the page's own title on the card, and on the Mac the two looked swapped. A
  link with a picture drew the title twice and dropped the page title.
- A hidden secret and a blurred Sensitive clip showed no title, and the foot line carried it in the app's place.
  1Password and Keychain show the name of an item and hide its value; a name the person wrote is not the secret.

## Decision
- **The person's title is a kicker above the content, and the clip's own title stays.** One Core rule serves both
  platforms: `CardTitles.link(custom:og:concealed:)` returns the kicker and the page title; `CardTitles.person(_:concealment:)`
  says whether a card may show the person's title at all.
- **Mac, a link with no picture, top to bottom:** the kicker (12 pt semibold, one line, click to rename), the favicon and
  host, the page title (13 pt semibold, two lines under a kicker, three without), then the path when there is room.
  When space runs out the path goes first, then the page title's second line; the kicker and the host never do. The
  rename field takes the kicker's place and line height, so renaming does not move the card.
- **Mac, a link with a picture:** the picture fills the card; on its gradient the kicker (one line), the page title,
  then the host. The line of facts carries no chip of its own, so the title is not drawn twice.
- **Pictures, GIFs and colors stay full-bleed;** the person's title stays on its pill above the line of facts.
- **iPhone and iPad:** the kicker above the content, and in `LinkBody` a page-title caption above the host and path; in
  a link's picture pill the kicker over the page-title caption. VoiceOver says both titles.
- **A secret's title is shown** (`CardConcealment.showsPersonTitle`): a hidden secret and a card blurred by the content
  filter draw the title as the kicker above the lock, the mask or the eye, and the line of facts is back to
  "App · age · Secret". The page title of a covered link is the page's content and stays hidden.
- **The one exception is the screen-share cover and Hide Clip Contents:** no title anywhere, the line of facts and the
  VoiceOver text included. The iPhone's line of facts used to name the title under that cover; it no longer does.
- **The Mac's hover card** shows both titles of a link, the person's first.
- **The keyboard and AutoFill cards** follow the same rule from the titles their sealed set already carries
  (`QuickInsertEntry.customTitle` and `ogTitle`); no new field goes into any sealed file.
- **Not done:** the Recent Clips widget's tiles carry no title. Its tiles are drawn at three small sizes, and a title
  would change `WidgetClip`, the snapshot's size budgets and each tile's layout; that is its own change.
- **iOS collection title:** an open collection's name starts at the wordmark's leading edge in `.title3` bold, one line,
  truncated at the tail, and stops before the trailing controls. The fixed-width `ViewThatFits` that centered a short name
  is gone.

## Consequences
- A snapshot of every link card and of every covered card changes; `make pictures` and `make teaser` retake the shelf.
- The foot line of a card never carries the person's title any more; the face always has a place for it.

## Docs affected
- `decisions/README.md`; `decisions/0068-the-source-apps-color-and-icon-and-the-foot-glow.md` (a correction of its glow
  numbers to the code's)
- `README.md`; `docs/feature-reference.md`; `docs/guide/` (titles); `docs/design/website-shelf-spec.md`;
  `docs/design/ios-library.md`
