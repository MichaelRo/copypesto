# 0015. Cards put content first with one foot line, ten clip colors, and one unified menu order across Mac and iOS

Status: Accepted

## Context
Clip cards across Mac, iOS, extensions and the website demo must put the copied content first without header chrome
crowding the shelf, place pictures predictably by shape and kind without cropping screenshots or muddying transparent
logos, give users a consistent ten-color organization system without clashing with "Mark as Sensitive", and share one
predictable context menu order on Mac and iOS.

## Decision
**Content-first cards with no header (`CardTreatment`, `CardMetaLine`, Core/Runtime).**
- **No header on any card:** content starts `CardLayout.contentTopInset` (10 pt) from the top edge. Concealed cards
  (hidden secrets, screen-share covers, content-filter blurs, pending analysis) always keep `.standard` / covered
  layout (ADR 0003).
- **One line of facts at the foot (`metaLine`):** `⌘` shortcut number, 18 pt source tile, text (`App · age`; focused or
  hovered Mac cards add size, or `W × H` pixel dimensions on picture cards), and trailing status badges (expiry,
  snippet braces, `⌃` shortcut, pin, collection, secret category). `ViewThatFits` degrades gracefully without mid-word
  truncation; paste count lives in the hover card/VoiceOver; `CardMetaLine.showsPin` hides redundant pin badges beside
  snippet braces or `⌃` shortcuts.
- **Short text & plain links (two steps, `CardTreatment`, `LinkDisplay`):** single-line non-code text up to 24 chars is
  24 pt semibold (≤ 2 lines); 25–48 chars is 18 pt semibold (≤ 3 lines). Plain links (no metadata/preview image) lead
  with their real `URLComponents` `host[:port]` (dropping user info; never trusting `ogSiteName`; never displaying query
  or fragment tokens) at 24 pt (≤ 24 chars) or 18 pt (shrinking down to 0.7× before truncating) above 11 pt path
  (≤ 80 chars). On iOS, links with an `ogTitle` also render host-first in `CardFace`.
- **Colors:** the card is the color fill; hex/value sits bottom-left using `CardInk` (≥ 4.5:1 black or white ink).
- **Titles (`CardTitles`):** a user-given title sits as a **kicker above the content** (leaving a link's page title
  intact below it, never duplicated in the foot line). Shown on hidden secrets and content-filter blurs
  (`CardConcealment.showsPersonTitle`), **never** under screen-share or Hide Clip Contents covers (ADR 0003).
- **Picture placement (`PictureFit.decide`, `PictureFrameLayout`, shared across Mac, iOS, keyboard, AutoFill, widgets):**
  - Aspect ratio relative to the card: fills in `0.71...1.20` (GIFs `0.49...1.64`), otherwise fits whole over a blurred,
    darkened backdrop (blur 14, 35% black on Mac/iOS).
  - Screen captures (by source app `ScreenCaptureApps` or `{Exif}UserComment == "Screenshot"` in `PictureSignals`,
    ADR 0006) fill only if cropping ≤ 10%; otherwise shown whole.
  - Transparent pictures (`PictureSignals.hasTransparency`, ADR 0006) are always shown whole on the card's own ground
    (`PictureBackdrop`, never over a blurred smear; PNG thumbnails in snapshots).
  - Very tall pictures (< 0.4 reference aspect, e.g. receipts) fill from the top; small icons/pictures smaller than the
    card are never stretched past 2× pixel size (≤ 64 px drawn crisp).
  - Fitted pictures reserve at most 18 pt at the foot while facts sit on `PictureScrim` pills (≥ 4.5:1 over white, no
    header scrim).

**Ten clip colors (`ClipMark`, `ClipMarkStyle`, `MarkStyle`).**
- User-facing copy uses **Color** (`Color`, `Remove Color`, `Change Color`, Smart Collection `Color` / `Colored`,
  VoiceOver `colored <color>`), avoiding overlap with Privacy's "Mark as Sensitive". On-disk, sync and backup keys stay
  `ItemMetadata.mark`, `SyncCuration.mark` and `PredicateRule.Field.mark` (raw strings, unknown values round-tripped
  unchanged by older builds).
- Ten colors (light/dark, contrast-verified by `MarkStyleTests`): Red, Orange, Yellow, Green, Blue, Purple, Pink, Teal,
  Brown, Graphite.
- Always uses the `Both` presentation (no Mark style setting): top-edge tab plus subtle wash on text-like cards (12%
  light / 10% dark, ≥ 7:1 ink and ≥ 4.5:1 muted text, kept on selected text cards too; pictures, colors, thumbnails and
  covered cards take the tab without wash). The dot steps aside whenever both tab and wash are shown (`showsDot = differentiateWithoutColor ||
  !(showsTab && showsTint)`); under Differentiate Without Color, each color draws its distinct `MarkFigure` shape.
  Keyboard, AutoFill and widget tiles carry no clip color.

**Unified card menu order & bulk actions (`CardMenuModel`, `ShelfBulk`, Core).**
- Both platforms render ordered groups from `CardMenuModel`:
  - Mac: Use, Open (including Show `⌘E` on hidden clips), Organize, Privacy (submenu: Mark as Sensitive, Always Cover
    Clips from App, Treat as Secret, Not a Secret, Hide Again `⌘E`), then Delete alone and last.
  - iPhone: top icon row (Copy, Share or Show on hidden clip, Pin, Delete), then Open, Organize and Privacy groups.
    *Make Snippet…* lives in clip details on iPhone.
- **New Collection…** sits last in Move/Add to Collection and triggers on drop onto `+`, creating and filing as one Undo
  (`CollectionStore.create(_:moving:)`). Smart collections are never drop/move targets (`CollectionTargets`).
- **Selection actions (`ShelfBulk`):** Color, Mark as (Not) Sensitive, Treat as Secret, Pin and Move to Collection apply
  to multi-card selections as one Undo step (hidden secrets are skipped by bulk actions and counted; Not a Secret and
  Always Cover App stay single-clip).
- **The Mac menu on a selected card** (`CardMenuFacts.selectionCount`): a header with the count, then Paste All and Copy
  (only when every clip is text), Paste One by One, Show, Pin, Move to Collection, Color, Set Expiry, Privacy and
  Delete, each for the whole selection. Rows that suit one clip are left out, not greyed.
- **No menu row has a bare Return as its key equivalent.** AppKit runs a key equivalent before the highlighted row, so
  Return on Copy or Delete pasted. ⇧Return stays on Paste as Plain Text.
- **Menus read the shelf live (`ShelfContents`).** `CardActions` always compares equal, so a card keeps its first
  closures; they read a reference, never a snapshot of the clips or the selection.

## Consequences
- Every surface shares one tested layout, contrast, picture-fit, color and menu grammar from Core.
- Legacy `mark` keys require zero store, backup or sync migration.
- Tests: `CardTreatmentTests`, `CardMetaLineTests`, `CardTitlesTests`, `CardInkTests`, `PictureScrimTests`,
  `PictureFitTests`, `MarkStyleTests`, `ClipMarkTests`, `CardMenuModelTests`, `ShelfBulkTests`,
  `ClipboardCardTests`, `ClipboardCardTests+Marks`.

## Docs affected
`docs/design/website-shelf-spec.md`, `docs/design/ios-library.md`, `docs/guide/using-pesto.md`,
`docs/guide/iphone-and-ipad.md`, `docs/feature-reference.md`, `docs/retired-terms.txt`, `README.md`.
