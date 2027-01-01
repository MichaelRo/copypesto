# The iPhone and iPad library: one page of Pesto cards

Approved on 2026-11-14 after two design consults; built in `Sources/Mobile` (ADR 0020). The page has to look
and feel like Pesto's shelf: the clip is the card, newest first, ready to use.

## The page
- **Compact width** (an iPhone, an iPad window that is narrow) uses one stack. The All view shows the Pesto wordmark.
  Other scopes show Pinned or the collection name, in `.title3` bold on one line starting at the wordmark's leading edge and
  ending in an ellipsis before the trailing controls (no fallback size; ADR 0015). Settings is on the leading side and the trailing
  controls include the icon-only system Paste button. The chip row sits above the grid. iOS puts the search field
  in the bottom toolbar on iPhone.
- **Regular width** (`PadLibraryView`): a two-column `NavigationSplitView`. The sidebar lists All Clips, Pinned and the
  collections with New Collection; Settings is in its toolbar. Search sits in the grid's top toolbar. A clip opens in a
  trailing `.inspector`, only on demand. With the sidebar hidden the grid carries the chip row and the gear
  (`LibraryChrome.showsChipRow`, driven by the size class and the column visibility, never by the device). A regular
  width under 800 pt (an iPad window in Split View) starts with the sidebar hidden (`LibraryChrome.initialColumns`).
- **A foldable iPhone** follows the same rule as an iPad window: folded it is compact and gets the phone layout;
  unfolded it is regular and gets the iPad layout, with the sidebar hidden while the width is under 800 pt. The root
  decides the columns from the width in either class and builds the split view only once they are decided, so an
  unfold never shows the sidebar and then hides it (`LibraryResizeHostingTests`, at 375, 700 and 800 pt).
  Fold-specific checks (the hinge, a half-open posture) wait for a device.
- **A change of layout** (an iPad window resized across the compact boundary, a fold or an unfold) tears down one
  layout and builds the other, so what the person is doing lives in `LibraryModel` above both: the scope, the search,
  the open clip, the unsaved text draft (in memory for the same clip and content revision), and the first
  visible card, which the grid scrolls back to (`scrollPosition`). `LayoutSwapUITests` flips a forced size class on the
  iPad simulator, because XCUITest cannot
  resize a window.
- **Chips** (`LibraryChip.row`): All, Pinned, each collection, then "+". While a search is open the row adds the six
  kinds (Text, Links, Pictures, Colors, Code, Files) after a divider and drops "+"; kinds appear nowhere else. A kind
  narrows the scope; ending the search clears it (`LibraryFilter`). A collection chip's menu edits (name, icon, color) or deletes it
  (both undoable). Chips are Pesto's own: a wash of the accent or the collection's color, stronger with a check mark
  when chosen; never glass.
- **Grid** (`CardGridLayout`): `LazyVGrid`, 12 pt gaps and 16 pt margins, columns of at least 190 pt: two on an iPhone
  in portrait, three in landscape, four or five on an iPad, one at an accessibility text size. Cards keep the Mac
  card's 10 by 9 shape and 12 pt continuous corners, a 0.75 pt hairline (0.45 under Increase Contrast), a soft shadow (4 pt, 8% in light, 24% in dark),
  white on a light ground and, on a dark one, the theme's ground lifted one step (`AppTheme.cardHex`, ADRs 0013, 0017).
- **Order while looking** (`GridOrder`): a copy moves the clip to the front of the history at once, but the grid keeps
  the order it had until the app returns to the front, a pull to refresh, or a change of scope or search; a clip new to
  the grid (a capture, a sync, one that left the scope and came back) is placed by the history's order: after the
  nearest clip above it that the grid already shows, or at the top when none is. Ages at the cards' feet move once a minute (one task in the grid moves
  the minute its cards read; a `TimelineView` around the grid kept it from drawing any change until its next tick).
- **Pull to refresh** runs one sync exchange when sync is on, then takes the history's order again (Settings → Sync
  also has Sync Now); a background refresh exchanges now and then while the app is away (`SyncExchange`).
- **New Collection and Edit Collection** are one sheet: a name, an icon from Core's `CollectionSymbols` and a color from
  `CollectionPalette` (the Mac's lists; an emoji or another icon a Mac set stays offered), saved through
  `CollectionStore` as one undoable change. Sidebar rows and chips show the icon in the collection's color.
- **Clipboard on open** (`ClipboardOffer`): when the clipboard changes while Pesto is open or while it is away (only its change count and
  whether it holds text, a link or a picture are read, which iOS does not ask about), a banner "Add what you copied"
  offers it with the system Paste button. With Settings → Clipboard → "Add copies when Pesto opens" on (off by
  default) Pesto asks to read the clipboard when it opens. While Pesto is already open it offers new copies. Pesto's
  own writes do not trigger an offer.
- A cold launch lands on All at the top with no keyboard. The Paste button appears when the clipboard holds supported content. The "nothing is saved
  this session" line stays above the grid.

Link Preview shows the clip's title and address and the cached picture when Link Previews is on. Open Link opens the
page in the browser.

## The card (`CardFace`, built on Core's `CardTreatment`)
| Clip | Card |
|---|---|
| Text | 48 characters or fewer on one line: Core's 24 or 18 pt semibold. Longer: callout, whole lines only. |
| Code | Footnote monospaced. |
| Link | Host semibold on one line (Core's size, shrinks to 0.7), path in caption and secondary; its stored preview picture fills the card instead when there is one. |
| Picture, GIF | Fills the card when its shape is near the card's (0.8 to 1.35 on a 10:9 card, a GIF 0.55 to 1.85; a screen capture only when that crops a tenth or less), a very tall one (a receipt) from its top; otherwise shown whole over a blurred, darkened still copy (a transparent picture always shown whole, on the card's own ground, ADR 0015), from the top to 18 pt above the foot for a tall one, just above the facts for a wide one, at most twice its size for a small one (ADR 0015). A screenshot is told by its source app or by the mark in its own file. Facts on pills; a GIF pill. A GIF plays while its card is on screen and not covered, from frames decoded off the main thread within a memory budget (`GIFFrames`); under Reduce Motion it shows its first frame. |
| Color | The card is the color; the text and facts in black or white by Core's `CardInk`. |
| File | Document symbol, name and folder. |
| Secret | The mask, a lock, the category at the foot, an eye that asks for Face ID (`SecretReveal`); after Show, the start of the text and Hide. |
| Picture being checked | With the content filter on, the same quiet placeholder a picture shows while it loads (a faint ground and the photo symbol, no words) until its verdict; nothing of the picture is decoded meanwhile (ADR 0006). A large text being checked shows a small spinner and Checking. |
| Covered otherwise | The eye-slash symbol and the kind, nothing else; under the screen-capture cover or Hide Clip Contents (ADR 0020) a Show button that uncovers that card until the cover returns. |
| Locked | No card at all: the lock screen replaces the library (ADR 0020). |

**The foot glow and the app's icon** (ADR 0013): a clip copied on a Mac carries its app's color, and the Mac's sync
catalog gives its icon, so the foot line leads with the icon (16 pt) and the card's foot glows faintly in that color
(Core's `CardGlow`; not on pictures, colors or covered cards; off under Increase Contrast). A clip made on the
iPhone, or from an app whose icon is nearly grey, glows faintly in the theme's own color instead (muted, never
the accent's full strength).

**The foot line** (`CardFootLine`, on Core's `CardMetaLine`): the app's name, or "Another device", or for a clip made on
this device the device's symbol and how it came in (Pasted, Note, Shared, Dropped, Shortcut; ADR 0002), or the device's
name for one made before that was kept; a synced clip without a name shows only its age; a title the person gave
is not in the line: it sits above the content as a kicker (a link also shows the page's title under it, a covered secret or sensitive clip shows the kicker above its lock; the screen-share cover shows none; ADR 0015). Then the age, then the color mark's dot (none where the tab and the tint both show; always, as a shape, under Differentiate Without Color; ADR 0015), then the collection and pin marks; a marked card also carries a 28 × 3 pt tab of its color on its top edge (ADR 0015). No ⌘ numbers, no size.

## What a person does
- **Tap, with *When you tap a clip* set to Copy**, copies (a secret too, without showing it, `localOnly` and gone after two minutes), moves the clip to the
  front, flashes an accent ring, plays the success haptic, says "Copied" in a small toast and to VoiceOver. No Undo on
  a copy. Return copies the focused card.
- **Tap, with *When you tap a clip* set to Open** (`CardTap`, ADR 0012): every clip opens in Clip Details, a hidden
  one still hidden; its picture opens full screen from there. Each card except a file's carries a Copy button at the end of its foot line
  (`CardCopyButton`), which goes away while selecting.
- **Long press** (one order, `CardMenuModel`, ADR 0015): a large preview and a top row of Copy, Share (Show on a hidden
  clip), Pin or Unpin and Delete (destructive, Undo offered), drawn as a palette of four icons (each has its VoiceOver
  label). Below it: Open, Copy As (the Mac's text transforms for text, code and links; a color's formats;
  Recognized Text, Page Title and Preview Image where a clip has them), AI Actions and Save to Photos (a picture;
  add-only Photos permission); then Add to Collection (New Collection… last, which files the clip in what it creates as
  one Undo step; smart collections are not offered), Color (ten colors and Remove Color, ADR 0015), Details, Edit Text…
  (text and code) and Select Clips; then Privacy (Mark as Sensitive, Treat as Secret, Hide Again). Make Snippet… sits
  under a text clip's card in the detail, and a snippet's card is its editor, with Insert ▾ under it and *When you
  copy* below (ADR 0016). A text clip is the icon row and nine rows, which fit an iPhone 17 without scrolling. A snippet that asks for values (ADR 0016) opens a small sheet before Copy: its fields, and a system Paste
  button for `{{clipboard}}` (never a silent read); selection and app name stay empty on iOS. The same copy actions are
  in the detail's More menu. SwiftUI gives a grid no "tap the preview" hook, so Details is
  the way into the detail.
- **Drag**: a card that nothing covers drags out as text, a URL or its picture, with its id visible to Pesto alone
  (`ClipDrag`, an exported type with `.ownProcess` visibility). A drop on a sidebar collection files the clip there; a
  drop of a card back on the grid is ignored; text, links and pictures from other apps dropped on the grid are kept.
- **Detail** (ADR 0016): a sheet with medium and large detents on a compact width, the inspector on a regular one,
  on the theme's ground, Copy, Share and More (Pin, Delete) in the toolbar. From the top: the title (`.title2` bold,
  placeholder "Title"), the clip as its Pesto card (the grid's fill, corners, hairline and shadow) with its facts once
  at the foot (`ClipDetailFoot`: the app's icon and name, when, how long), a row of chips (the collection, the color with its
  dot or "Color", the expiry and Sensitive or Secret only once set, the tags as `#tag`, a dashed "+ Tag";
  `ClipPropertyChips` decides which property chips show and which offer a change, the card menu's own actions make it;
  a chip with no change to offer is an outline with no fill),
  the card carrying its color's tab and wash as the grid card does, the note in a labeled box, then Similar Clips (`ClipDetailLayout`). Everything is edited
  where it is shown, with no mode: a text, code, link or color clip is typed into on the card (`ClipTextEditor`), its
  ring turning the accent while it has focus; leaving it (another field, Done, a swipe down, another clip) saves through
  Core's `updateText` (ADR 0016), with the Undo banner in the sheet. Opening a clip never raises the
  keyboard; Edit Text… in the card's menu opens it with the cursor in the card. A text over 20,000 characters shows its
  beginning and opens the editor on Edit Text. A hidden clip is typed into only after Show; a picture or a file is
  only shown. Title, note and tags save through `ClipEditor` when a field is submitted or loses focus, and only when
  they changed.
- **Selection mode** follows Mail and Files: the top bar holds Select All (Deselect All once everything listed is
  selected) on the left, the count ("2 clips selected") as the title and Done on the right. The bottom bar holds action
  icons only (Copy All, Move to Collection, Color, Mark as Sensitive, Pin, Delete), evenly spaced, each a labeled
  44 pt target. If the icons ever outgrow the width, the bar scrolls sideways rather than truncating; six fit at the
  largest accessibility size on the narrowest iPhone (`SelectionLayoutUITests`).
- **Keyboard** (iPad): ⌘N new note, ⌘F search, ⌘I details of the focused card, ⌘C copy selected textual clips (outside search/detail/editors), ⇧⌘C copy, ⇧⌘P pin (⌘P is Print), ⌘⌫ delete with a
  confirmation, ⌘Return Ask Pesto (while searching), all in the menu a held ⌘ shows.
- **VoiceOver**: a card is one element ("Link, copypesto.net, Safari, 4 minutes ago, Pinned"); activating copies, or opens with *When you tap a clip* on Open, which adds a named Copy action (or toggles selection during multi-select);
  actions Details, Pin, Share, Show (Hide once shown) and Delete. The detail's picture says its kind, its size and the start of any text read in it.

### A locked collection (ADR 0003)
- The chip's menu (and the sidebar's) has Lock Collection / Unlock Collection for a plain collection; a locked chip shows
  a lock as its icon and says Locked to VoiceOver. Until it is opened, the library shows "This collection is locked"
  and Unlock (`LockedCollectionView`); opening asks through `SecretReveal` and closes with `hideAll()` (leaving the
  foreground, the History Lock). Its clips never appear in All, Pinned, search or a smart collection
  (`LibraryScope.ids(collectionLock:)`), nor in the widget, the keyboard, AutoFill or Shortcuts.

## Search and filters
Search reads the history index, then adds clips that match by meaning (`SemanticSearch`, the Mac's threshold and
order: after the text matches) when the on-device model is available. While searching the chip row also offers `When` (Today, Yesterday, Last 7/30 Days, Last 1/3/12 Hours, or a Custom Date Range sheet), `From` (source apps with clip counts), `Sensitive`, `Other Devices` (clips that arrived by sync), and `Ask` (`PadLibraryView` keeps the filter chips visible while searching even with the sidebar open). `Copy All` in `MobileSelectionBar` joins multiple selected text/code clips (`⌘C` or the action bar button) while preserving secret protection. `ClipDetailView` surfaces look-alike clips (`Similar Clips` + `Save as Snippet…`), peer device names, and source apps, while `Settings → Data → Insights` presents `MobileInsightsView`. Link previews are fetched once for a
link card on screen (`LinkPreviewLoader`), only with Settings → Privacy → Load link previews on (off until the welcome's step two switches it on, with the switch in view, or the person does; ADR 0012) and never while locked or while the welcome is open. A GIF copied in Safari arrives as a still and its address,
and the whole GIF is fetched under the same switch (`RemoteGIFFetcher`), only after the still's content-filter verdict, and screened itself when the still passed (ADR 0006). Settings → History has Keep clips for and Keep
at most with the Mac's choices and defaults, swept at launch and, at most hourly, on return to the foreground.

## Motion
Only `Motion.animation` with the four named curves: cards entering and leaving the grid (one clip added or removed;
`ListChangeMotion`), the chip and the Copied ring, the toast, the detail card's ring, and the lock screen fading in
(the library leaves at once, so no card stays drawn while it fades). Nothing under Reduce Motion, nothing before a tap.

## Theme
`MobileAccent` resolves the ground and the accent with `MobileTheme` (Core's `AppTheme`, `AccentChoice` and
`ContrastRatio.readable`, as the Mac's roots do) and sets `pestoAccent`, `pestoAccentLabel` and `pestoSurface` once.
Settings → Appearance has the theme, System, Light or Dark, the accent and the app icon (the four theme icons, chosen
on their own: iOS confirms each change with an alert), set on every window's `overrideUserInterfaceStyle`
(`MobileAppearanceBridge`).
Per device: these preferences are not synced. Liquid Glass is only the system's bars, search field, sheets and menus.

## The Recent Clips widget (ADR 0023)
Pesto cards at widget scale on the theme's ground carried in the snapshot: one card fills the small widget, two sit
side by side in the medium one, two by two in the large one and two by four in the extra large one on iPad (ADR 0023);
medium and large page with chevrons and dots, back to the first page after a newer snapshot or ten minutes. A color fills its card, a picture fills it near a
card's shape, a link leads with its host, short text is large, one foot line gives the source and `CardAge`. The
widget's own setting chooses what a tap does: Copy (in place for a short text, else Pesto copies and flashes the card),
Open in Pesto (the detail) or Open the Clip (a link in Safari); Show chooses Recent, Pinned or Collection, and then
which collection, from those the snapshot carries (ADR 0023): "No clips in this collection yet" when it is empty,
"Choose a collection" when none is chosen or it is gone. With the History Lock on it says "Locked" and "Open Pesto to see your clips." unless "Show clips in widgets, AutoFill and the keyboard while locked" is on (ADR 0020).

**Lock Screen widgets (ADR 0023):** Pesto offers circular, rectangular, and inline accessories. iOS controls
whether the widget shows clip details when the device is locked. A redacted widget has a generic label and opens no
clip. **When Chosen** still sets whether an eligible clip is copied, opens in Pesto, or opens its detail.

## The keyboard (ADR 0022)
Optional, added in iOS Settings. No letter keys. A small shelf (ADR 0022): chips like the Mac shelf's (All, Pinned,
Snippets, then the collections chosen in Settings → AutoFill and keyboard → Collections), and the clips as small Pesto
cards in a row that scrolls sideways, two rows on iPhone and one on iPad, each with the kind's glyph and a laptop when
it came from another device; snippets shown as they would insert. Selected text adds a *Save Selection* chip at the
front that saves it as a clip (ADR 0022); search is the search key's page. A "123" pad of numbers and punctuation; Space, Return and
Delete, with the globe key when iOS asks for it. A tap inserts and returns to the person's keyboard, or stays, as
"Return to my keyboard after inserting" says; a long press does the other. Without Full Access the pad and one line on Full Access;
with no set one line on turning on Insert from Pesto; with an empty one "No text clips yet." The magnifying glass opens
the search page (ADR 0022): Pesto's own search field, a tray of matches whose rows follow the keyboard's size, the letters of the person's own keyboards with shift and accents (Korean composed), and Done; the page is 340 to 438 points tall on an iPhone. The shelf's bottom row is iOS's (123, globe, space, delete, return); a Pesto chip at the end of the chips opens settings inside the keyboard.

## FAQ for the release notes: Add Clipboard to Pesto
The guide has no iPhone section until the app is released (ADR 0020), so this entry waits here and moves to
`docs/guide/faq.md` with the rest.

**How do I add what I copied without opening Pesto first?** Shortcuts lists "Add Clipboard to Pesto" (Pesto's own
action; Siri answers "Add my clipboard to Pesto"). It brings Pesto to the front, reads the clipboard, adds it as a clip
that says it came from a Shortcut, and says "Added to Pesto." Pesto opens because iOS lets only an app on screen read
what another app copied; iOS asks to allow the paste unless Settings → Apps → Pesto → Paste from Other Apps is set to
Allow. A locked history (Face ID) adds nothing until you unlock.
- **Action Button** (iPhone 15 Pro and later): Settings → Action Button → Shortcut → choose "Add Clipboard to Pesto".
- **Back Tap**: Settings → Accessibility → Touch → Back Tap → Double Tap or Triple Tap → choose "Add Clipboard to
  Pesto" under Shortcuts.
- **An automation**: Shortcuts → Automation → New Automation → App → Safari → Is Closed (or any app), Run Immediately →
  New Blank Automation → add "Add Clipboard to Pesto". Copy in Safari, close it, and the clip is waiting.

## The welcome (ADR 0012)
Two steps once over the library, mirroring the Mac welcome's flow (iPhone full screen, iPad form sheet; Skip on step 1, Back and Done on step 2; Settings → Show Welcome Screen). Continue, Back or a horizontal swipe moves between them (ADR 0012), with Sync, Keyboard & AutoFill, History Lock, Load link previews and More Options… (Universal Clipboard and 90-day new-install retention) on step 2, then a one-time AutoFill tip after the first pin or snippet. `-UITest` launches skip it unless `uitestShowsWelcome` / `uitestShowsAutoFillTip` is set.

## What pass 3 brought over (ADR 0020)
- **Decode JWT**: in the menu of a hidden token, after the same Face ID question as Show; a sheet with the header, the payload, the times and "Not verified"; Copy Payload copies it as a secret.
- **Copy As** leads with JSON and Markdown for a clip that qualifies (a table, a JSON document, HTML), as the Mac's does.
- **GIF**: a GIF shared into Pesto, pasted or dropped keeps every frame; Share from a card or the detail hands over a `.gif` file.
- **AI Actions** (a submenu of a card's menu and the detail's More menu): Summarize, Key Points, Professional, Concise, Translate and Extract on text and code, Describe Image on a picture, on Apple's on-device model. Greyed out with the reason while it is off or getting ready; hidden on a device that never can; never offered for a hidden clip. The answer is a sheet with Copy (kept as a clip) and Done. Settings → Apple Intelligence has the one switch.
- **Ask**: while searching with words typed, an Ask chip leads the filters; one tap makes the kinds and the date from the sentence, shown as one chip that takes them off again.
- **Smart collections**: New Collection → Smart, then rules as grouped Form sections; Edit Collection shows them again.

## Left out on purpose
A tab bar, a list or a list/grid toggle, sort menus, swipe actions, a pushed detail screen, a Kinds
section, a keyboard with typing keys (the optional keyboard has none, ADR 0022), glass on a card, reading a long text for AI a part at a time (the Mac does; the iOS answer says how much was read).

**All Clips stays newest first, not pinned first** (assessed 2026-11-26; aligned in AutoFill 2026-12-20). The library,
keyboard, and AutoFill All views all keep newest clips first so the clip just copied stays at the top, and Pinned is
already one chip away.
