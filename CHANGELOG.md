# Changelog

All notable user-facing changes to Pesto are documented here.
Format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

---

## [1.15.0] - 2027-01-01
The shelf slides better, and the lid closes tighter.

### Added
- **Choose what a tap does on iPhone and iPad**: Settings → History & Capture → *When you tap a clip* is **Copy** or **Open**. With Open, a clip opens in Details and each card except a file’s gets a **Copy** button. It starts on Open, also when you update; choose Copy to have a tap copy as before.
- **One place to open a clip on iPhone and iPad**: Details replaces the separate Preview. Tap a picture there to see it full screen and zoom in.
- **Keep your clips when you change iPhone or iPad**: when a new device can’t open the clips that came with it, Pesto now offers **Restore from Backup…** and **Set Up Sync…** right there, before **Start With Empty History**. If you have 100 clips or more with neither Sync nor a recent backup, Pesto reminds you once.
- **Select while you search on Mac**: with clips selected, click a card to add or remove it, or press **⌥Return** or **⌥Space** on the focused result without leaving the search field. **⌘K** and the right-click menu offer **Select** and **Deselect**.
- **Link cards for GitHub Enterprise and self-hosted GitLab**: pull requests, merge requests, issues, commits, and releases on your own host are recognized from the link alone, and a title your browser copied with the link is kept. Neither makes a network request.
- **Keep a copy Pesto skipped**: when a screenshot or another ordinary copy is skipped only because a password manager was in front, the Mac shelf and menu bar offer **Keep This Clip** once. Copies an app marks as private are never offered.
- **Drag several clips out at once on Mac**: select clips and drag them together into an app, Finder, or the desktop.
- **Remove photo metadata when you drag**: turn on *Strip photo metadata when dragging out* in Settings → Privacy to leave out details such as location. It is off by default.
- **New Snippet on iPhone and iPad**: the button now sits in the New Note toolbar, and the empty note has a placeholder.

### Changed
- **Smoother scrolling through long histories**: the Mac shelf and the iPhone and iPad library reuse a small set of cards as you scroll, keep less picture data in memory, and pause animated GIFs while the shelf moves.
- **Faster keyboard, AutoFill, and widget updates**: Pesto prepares the clips they show in less time after you copy or unlock.
- **⌘A in an empty search field does nothing on Mac** unless a filter chip narrows the clips, so it no longer selects your whole history.
- **Fewer menus in the iPhone and iPad settings**: settings with two choices now change with one tap.
- **Short code clips wrap**: one or two lines of code use the height of the card instead of being cut off at the edge.
- **Updated Sparkle to 2.11.2**: the update installer now refuses an app that was swapped while it was being replaced. The security issue this release fixes (`GHSA-x8vx-9cjg-vr2f`) affects only apps without a developer signature, which Pesto has.

### Fixed
- **Sync on a new device**: an iPhone, iPad or Mac set up from an iCloud backup, a transfer or Migration Assistant now joins Sync as a device of its own, instead of getting stuck or sharing the old device’s identity in the sync folder.
- **Privacy and locks**: the History Lock removes `last-item.json` when it locks and at a locked launch. On iPhone and iPad, a cover going up hides every clip you had shown, and a secret that you edit or a sync changes is hidden again, even with its card scrolled out of view. A secret's note in Details waits until you show the clip, as on the Mac. Commands padded with long runs of spaces show all of their text on the card. A picture of a two-factor QR code is covered like any other secret.
- **Mac shelf**: the first letters typed after **⌘F** are kept, search in the shelf no longer affects the floating window, **Keep This Clip** no longer overlaps an empty search, and titles over link pictures are easier to read.
- **Fast typing on iPhone and iPad**: in a snippet, a note, or a clip’s text, the cursor no longer slips back a letter and scrambles the word.
- **iPhone and iPad**: a snippet with questions now asks them when you copy it from the opened clip, opening the keyboard in landscape no longer closes the iPad sidebar, the library keeps its place when an iPad window changes size, and cards and the sidebar fit the largest text sizes.
- **Memory after a very large copy**: refusing a 50 MB copy no longer leaves that memory in use on Mac.

## [1.14.0] - 2026-12-28
A lighter jar, clearer labels on every clip, and a tighter seal over every preview on disk.

### Added
- **Clip cards that look like what you copied**: every platform (Mac, iPhone, iPad, keyboard, and widgets) now gives each kind of clip its own face: rich link cards for GitHub, YouTube, Spotify, Apple Music, Zoom, Meet, Figma, Linear, Maps, and social sites; JSON key-value tables with `{}`/`[]` headers, bespoke file-type stationery icons, unified diffs, error traces, CLI and `curl` commands, XML, YAML, Dockerfile, GraphQL, CSS, and TOML lenses; Markdown checklists and TSV/CSV tables; calendar tiles, street addresses, tracking numbers, translucent split-alpha colors, UUIDs and IPv4s, big emoji or symbol glyphs, and collection symbols right in card footers. You can search by card labels and link sites too.
- **Native macOS right-click menu and Clean Command**: Finder-style color mark dots right in the menu, Option-key alternates, native submenus, a single shelf-level menu host (`⌘K` opens reliably on the bottom shelf), and a new **Clean Command** transform (40 transforms in all).
- **Shorter two-page Mac welcome and compact About window**: a live sample-card shelf right in onboarding, a floating companion beside System Settings for permissions, a clear heads-up before macOS asks for Keychain access, and a tighter About window with links and diagnostics.
- **Share Sheet collection picker, iOS entity actions, and iPad polish**: pick a collection right inside the iOS Share sheet when saving a clip, act on phones, emails, addresses, dates, coordinates, and tracking numbers via **Open With** on iPhone and iPad, browse iPad Settings with a sidebar, and use expanded iPad hardware keyboard shortcuts right from launch.
- **Multi-select Show and Hide, preserved search selection, and sync conflict copies**: reveal or hide several sensitive clips at once, keep your selection intact while filtering, and save concurrent synced text edits as conflict copies instead of overwriting them.

### Changed
- **Zero plaintext clip previews on disk**: color values and masked secret previews are now AES-256-GCM sealed alongside every other preview (`previewCiphertext`), migrating older stores once at launch.
- **Less than half the app size, and faster everywhere**: sharing `PestoCore.framework` cuts the Mac app by more than half, release builds drop unused weight on both macOS and iOS, and PestoKeyboard, QuickInsert, hover cards, paste writes, and shelf first open are all faster.
- **Unified iPhone and iPad library and proactive widgets**: iOS cards match Mac faces, Pinned shows every pinned clip (including clips in collections), freshly added widgets populate on their own, and Settings reports one consistent keyboard and AutoFill status.
- **Updated Sparkle to 2.11.1**: includes the latest Sparkle security update (`GHSA-gp69-q8j4-86h7`).

### Fixed
- **Privacy, locks, parsers, and security boundaries**: History Lock gates Mac imports and exports cleanly, covers Pesto before the iOS app switcher takes a snapshot, clears `last-item.json` during screen-share covers, purges decrypted preview and thumbnail caches on lock or clear across the app, Keyboard, and AutoFill, and hardens JSON nesting depth, punycode IDN hosts, Unicode bidi overrides, Markdown heading spoofing, and oversized pasteboard reads.
- **Sync, backup, and importers**: Clear History and re-copies sync to every device, sync file presenters register off callback queues and tear down cleanly, backup recovery avoids stale-state crashes, and importers read current library versions with accurate counts across all supported apps.
- **macOS, iPhone, and iPad reliability and accessibility**: fixed Quick Look, Clip window, and floating window z-ordering, search popover and Ask feedback polish, Dock reopen behavior, large-text (XXXL) layouts across iPhone and iPad welcome, Settings, and cards, snippet punctuation spacing, GIF upgrades and resting GIFs, full-size keyboard pictures in light and dark mode, readable tinted widgets, and Mac file cards showing "On another device" on iPhone and iPad.

## [1.13.0] - 2026-12-21
A tighter lid on the jar, smoother motion on the shelf, and a few hundred corners sanded down across Mac, iPhone, and iPad.

### Added
- **Per-clip Not a Secret confirmation and Treat as Secret for pictures**: right-click a picture (or open **More** in iOS Clip Details) to hide it as a secret with **Treat as Secret**, and unmask a false-positive hard match (such as a card-like number or token) per clip after an explicit in-shelf or alert warning and Touch ID, Face ID, or your password without relaxing future detection. Revealing a clip on the shelf stays in sync with Clip Details.
- **Drag to pin, raised card numbers, and one-tap iOS `.pesto` import**: drop clips onto the **Pinned** chip on Mac to pin them, read recognized text in a scrollable Clip Details section, read raised card numbers in pictures better, and open shared `.pesto` collection files straight into the importer from the iOS Share sheet.
- **Language-agnostic Ask Pesto and larger animated GIF support**: Ask Pesto grounds filter keywords across languages (including Hebrew), and animated GIFs now scale adaptively up to 32 MB on Mac and 16 MB on iPhone and iPad instead of collapsing to stills.

### Changed
- **Faster iOS launch, 120 Hz scrolling, and keyboard polish**: moved link preview cache loading, launch migrations, and sync folder startup off the main thread on iPhone and iPad, reduced scroll redraw overhead, made AutoFill's *All* list newest-first, auto-hid the toolbar Paste button after consuming a copy, and refined the iOS keyboard layout.
- **Faster GIF decoding and backup baseline parity**: GIF card re-encoding runs on the interactive queue inside the sandboxed image decoder, and Clear History on Lock or Quit now lowers the automatic backup baseline to match a manual Clear History.

### Fixed
- **Security and sync**: sync checks your other devices’ keys and messages more strictly and tells you if a progress file is damaged instead of stalling. AutoFill and the keyboard now lock if the device clock is set back to before their list was last updated. Cached previews are removed as soon as you lock or if the history key is lost. Pictures, GIFs, and widget thumbnails are decoded in sandboxed helpers on Mac, and importers have tighter size limits.
- **Shelf, drag-and-drop, and AI reliability**: fixed picture drag crashes and dropping text clips as files into Notes, fixed canceled collection-chip drags leaving chips dimmed, fixed pressing Escape during an in-flight AI action leaving the shelf open, fixed deep-scroll shelf resets, fixed concurrent lookalike picture deletion races, and fixed deferred GIF upgrades when revealing blurred clips.

## [1.12.0] - 2026-12-18
### Added
- **Smart `@filter` tokens and search autocomplete**: type `@` in search to filter by kind, date, sensitivity, pins, snippets, colors, or source app (`@sensitive`, `@pinned`, `@snippets`, `@today`, `@yesterday`, `@week`, `@month`, `@link`, `@image`, `@code`, `@file`, `@color`, `@text`, `@remote`, `@marked`, `@app:` or `from:`). Mac shows a keyboard-navigable autocomplete list, and iPhone and iPad parse the same tokens.
- **PDF, video, and file sharing on iPhone and iPad**: the Share sheet now saves PDFs up to 10 MB sealed in Pesto. Videos and other files save as lightweight file cards with video poster thumbnails inside a compact confirmation sheet.
- **Reveal and edit secrets in Clip Details**: click **Show** inside the Mac Clip window to reveal a masked secret (after Touch ID or your password) or a blurred sensitive clip. You can then edit its text in place.

### Changed
- **Compact `.pesto` v3 collection exports**: exported `.pesto` files now use a compact compressed binary format with rich share sheet previews. Earlier `.pesto` and `.json` collection files still import as before.
- **Safe drag and drop for secrets and sensitive clips**: drag masked secrets and sensitive clips inside Pesto on Mac, iPhone, and iPad to reorder or file them without exposing plaintext. Dragging one to another Mac app transfers it in memory with no temporary file on disk, and stays blocked during screen sharing.
- **Menu bar updates and iOS keyboard polish**: **Restart to Update** replaces *Check for Updates…* in the Mac menu bar while a downloaded update waits. On iPhone and iPad, the keyboard return key shows a magnifying glass while typing (and **Done** when empty), Keyboard settings show a horizontal size preview, a tap inserts a clip directly, and AutoFill setup explains why iOS lists Pesto under *AutoFill & Passwords*.

### Fixed
- **Link previews, anti-CAPTCHA guards, and preview cache**: HTML preview downloads now stop once `</head>` arrives (up to 256 KB), so rich pages like `copypesto.net` load their title and image on Mac, iPhone, and iPad. Pesto skips network fetches for search-engine links, redirects, and CAPTCHA pages (including `share.google`, `g.co`, `goo.gl`, `search.app`, and Google CDN hosts). Per-host circuit breakers, canonical URL deduplication, and an encrypted bounded preview cache also cut CPU and memory use while scrolling.
- **iOS New Note ordering**: adding a note under *All* on iPhone and iPad now always creates the clip or moves it to the top of the library instead of silently deduplicating out of sight.
- **Ask Pesto grounding and sync reset recovery**: on-device Ask Pesto now checks its filters against your query so it stops adding unrequested filters. **Reset Sync** recovers automatically from epoch conflicts, join surveys run off the main actor, and sync errors appear in clear sheets on Mac, iPhone, and iPad.

## [1.11.0] - 2026-12-17
### Added
- **Review Your Setup**: inspect your recent usage and get tailored suggestions for keyboard shortcuts, AutoFill, backup, and sync across Mac, iPhone, and iPad, with 90-day default history on new Macs. ([ADR 0012](decisions/0012-settings-and-shortcuts.md))
- **Post-quantum sync and iOS inbox encryption**: X-Wing (ML-KEM-768 + X25519) key exchange for sync grants and the iOS share and keyboard inbox, hybrid Ed25519 + ML-DSA-65 sync signatures, and a sync suggestion prompting active pre-PQ users to rotate keys. ([ADR 0018](decisions/0018-post-quantum-sync-and-inbox.md))
- **Pairing by one-time code and Devices in This Sync**: pair a Mac, iPhone, or iPad by scanning or showing a one-time QR or text pairing code (carrying no key), and inspect verified devices in a read-only **Devices in This Sync** list. ([ADR 0017](decisions/0017-multi-device-sync.md))
- **Ask in the Pesto keyboard**: ask on-device Apple Intelligence directly from the iOS keyboard's search field, with a quick-insert toggle in Settings. ([ADR 0022](decisions/0022-ios-quick-insert-autofill-and-keyboard.md))
- **Sandboxed media and image decoding on Mac**: isolate local macOS image, GIF, and SVG decoding and media preparation in dedicated sandboxed XPC services (`PestoImageDecoder.xpc` and `PestoMediaHelper.xpc`) with hardened decode bounds across Core and iOS. ([ADR 0019](decisions/0019-sandboxed-media-and-decoding-isolation.md))
- **New Clip composer on Mac and iOS Snippets settings**: write a new clip or snippet directly from the Mac shelf, manage Snippets settings on iPhone and iPad, and see a live sync status row in Sync settings.

### Changed
- **In-place editing across Mac and iOS**: edit clip titles, notes, tags, and snippets directly in place in the Mac Clip window and iOS detail card, with automatic save-on-leave for text edits on iPhone and iPad, plus color, expiry, and privacy chips in iOS clip details. ([ADR 0016](decisions/0016-smart-snippets-and-clip-editing.md))
- **Keyboard search, capacity, and automatic capture**: carry more clips with sealed thumbnail sidecars, keep the search page at keyboard height, preserve search matches on Done, drop the Medium keyboard size (defaulting to System), and replace the Save button with Off or Automatically capture modes. ([ADR 0022](decisions/0022-ios-quick-insert-autofill-and-keyboard.md))
- **Mark renamed to Color**: rename "Mark" to "Color" and simplify color styling without a separate Mark style toggle, while keeping the source app foot glow on masked secrets. ([ADR 0003](decisions/0003-secrets-are-masked-and-shown-on-request.md), [ADR 0015](decisions/0015-cards-colors-and-menus.md))

### Fixed
- **Security, sync, and shelf reliability**: updated Sparkle to 2.11.0 (fixing `GHSA-rw5q-p75w-q253`), kept the iOS library scrolled to the top when new clips arrive, fixed RTL search field direction, smoothed GIF playback and Ask grid resets, prevented sync requests made as a pass ends from being dropped, preserved sender sensitivity judgments on sync, aligned shelf display limits and pending clip focus on reopen, paged `ModelContext` during sensitive-image rescans, and ensured delayed iOS text-edit merges redraw grid cards.

## [1.10.0] - 2026-12-06
### Added
- **Clip color marks and picture signals**: mark any clip with one of ten colors (Red, Orange, Yellow, Green, Blue, Purple, Pink, Teal, Brown, Graphite) from the card menu or selection bar, choose Tab, Tint, or Both under Mark style, and see fitted pictures and transparent logos cleanly on the card ground. ([ADR 0006](decisions/0006-the-capture-pipeline.md), [ADR 0015](decisions/0015-cards-colors-and-menus.md))
- **Learned sensitivity rules**: use Treat as Secret, Not a Secret, and Always Cover Clips from an App to teach Pesto per device without sending rules anywhere. ([ADR 0003](decisions/0003-secrets-are-masked-and-shown-on-request.md))
- **Paste Lines or Cells One by One and Then: Tab or Return**: split a text clip's lines or spreadsheet cells into a stack and advance between fields automatically. ([ADR 0009](decisions/0009-the-shelf-and-paste.md))
- **Clean AI Formatting and Fix Broken Lines**: two new text transforms in Paste As and Copy As, plus `UIColor`, CSS variable, and Tailwind outputs for color clips.
- **Pinned chip in the Mac shelf**: when you have uncollected pinned clips, a Pinned chip appears next to All in the chip bar.
- **iOS 18.0 support, animated GIFs in the keyboard, and timed mobile expiry**: lowered iPhone and iPad minimum OS to 18.0, added animated GIF caching and pasting in the Pesto keyboard, added timed clip expiry (1 hour, 24 hours, or 1 week) on iPhone and iPad, and added the one-time iPhone app QR announcement on Mac. ([ADR 0022](decisions/0022-ios-quick-insert-autofill-and-keyboard.md), [ADR 0001](decisions/0001-free-and-open-source-no-feature-gating.md), [ADR 0020](decisions/0020-ios-platform-architecture-and-locks.md))

### Changed
- **Refreshed brand art, dark appearance, and settings order**: updated to the Nunito wordmark, lowercase jar mark, 18 pt menu bar jar with capture lid lift, per-theme warm neutral dark grounds, History first in Data settings, and miniature appearance previews on iPhone and iPad. ([ADR 0013](decisions/0013-appearance-and-shelf-position.md), [ADR 0012](decisions/0012-settings-and-shortcuts.md))
- **English only.** The app, its extensions and the App Store listing are in English while the translations get a native review. The translations are kept, not deleted. ([ADR 0001](decisions/0001-free-and-open-source-no-feature-gating.md))

### Fixed
- **Finder shows the new icon after an update.** The first launch of each version asks macOS to read the app's bundle again, so Finder no longer keeps the previous icon.
- **Hidden shelf, Stack cover, keyboard, and sync reliability**: stopped background ingests from re-rendering a hidden prewarmed shelf, covered the Stack HUD preview during screen shares, failed closed when a clip blob cannot decrypt, coalesced rapid sync edits, improved iOS keyboard appearance and search contrast, and hardened link/GIF downloads and imports.

## [1.9.0] - 2026-11-30
### Added
- **The Clip window**: open a single clip in its own floating window for reading or reference while you work. ([ADR 0016](decisions/0016-smart-snippets-and-clip-editing.md))
- **Touch ID collection lock**: lock any collection on this Mac behind Touch ID or your account password. ([ADR 0003](decisions/0003-secrets-are-masked-and-shown-on-request.md))
- **Three-zone Find bar and Ask**: search with a centered field, language, app, and date-range filter chips, and on-device Ask queries directly from Find.
- **Make Snippet in place and QR actions**: convert any text clip into a reusable snippet in place, and act on QR codes and barcodes in images. ([ADR 0016](decisions/0016-smart-snippets-and-clip-editing.md))
- **Strict content filtering**: require verified pictures in strict media mode, with unified strictness controls across devices.

### Changed
- **Jar mark and card polish**: updated the app icon to the Pesto jar mark, added the Pesto wordmark to the About window, and tuned card foot glows and picture placement across themes. ([ADR 0015](decisions/0015-cards-colors-and-menus.md))
- **Menu bar and card menus**: enlarged the menu bar mark, simplified card menus, and restored search arrow editing and app-chip exclusions.

### Fixed
- **Sync, memory, and performance**: fixed deletion tombstones for folded pictures, preserved media and wipe semantics during sync exchange, avoided retaining live clips in hover details, and prevented blank frames when switching collections.

## [1.8.0] - 2026-11-20
### Added
- **Share and import collections**: export any collection as a `.pesto` file (with its pictures) from the shelf or Settings, and import it by opening the file or dropping it onto Pesto.
- **Card titles and `{{selection}}` snippets**: give clips custom titles shown across card faces, use `{{selection}}` in snippets, and paste any text clip as a file.
- **More importers**: import images across clipboard managers and import from Maccy 1.x.
- **App chips in reach**: step through app filter chips from the keyboard with `⌥⌘[` and `⌥⌘]`.
- **12 new languages**: Spanish, French, German, Japanese, Simplified Chinese, Portuguese (Brazil), Hebrew (RTL), Russian, Ukrainian, Korean, Italian, and Czech.

### Changed
- **Edit Text on the Mac**: edit a text clip in place in a dedicated editor window, and inspect Settings panes that fit cleanly in a single viewport.
- **Clearer framing and status**: whole-picture `PictureFit` framing, custom titles on cards, iCloud quota status in sync, and a menu-bar notice when macOS hides Pesto's icon in a crowded menu bar.
- **Mac widget setting**: a Recent Clips widget toggle in Settings → General (active when signed with the Mac widget profile).

### Fixed
- Synced history now sends clips a first device had not yet uploaded, OCR secret scanning covers recognized text in pictures, and Undo banners no longer clip behind other shelf banners.

## [1.7.0] - 2026-11-13
### Changed
- A clip card has no header any more: the clip starts at the top of the card, and one line at the foot shows its ⌘ number, the app it came from (icon and name) and how long ago. The size joins that line on the card you are looking at. Text cards show more lines. ([ADR 0015](decisions/0015-cards-colors-and-menus.md))
- The shelf's buttons are chip-shaped, the search filters sit in one row, a hidden or covered card shows its number and age at the foot, and the search field grows out of its button.
- Every animation in Pesto now uses the same four motions, so the shelf, the search bar, toasts and settings move alike.
- The setup steps and the theme pictures in Settings fill their space.
- Switching collections quickly and holding the collection shortcuts are smoother, and the first open after a launch is faster.

### Fixed
- A GIF on a page named for it (a Tenor or GIPHY link) plays on its card, and a picture copied from a browser that sends the animation as WebP is kept as a GIF.
- After Show, a hidden clip's menu says Hide.
- Importing from Paste reads the pictures and files it keeps outside its database.
- An app with no bundle identifier no longer opens a random collection.
- New installs start with better defaults, and token-like names are no longer taken for API keys.

## [1.6.0] - 2026-11-08
### Changed
- Popovers for animated GIFs preserve their full bounds and aspect ratio without letterbox clipping.
- Link preview fetching introduces per-host queue throttling to prevent request floods and rate-limiting.
- HTML entity decoding in URL metadata safely preserves ampersands and prevents double-expansion.

### Added
- Sensitive media detection screens OCR text recognized inside pictures and conceals sensitive images behind Touch ID and account password protection.
- Retina image pasting writes dual PNG and TIFF companion flavors to ensure crisp rendering across all macOS apps.
- Keyboard navigation across large histories applies active debounce protection.

## [1.5.0] - 2026-11-08
### Added
- Settings, General: **Install updates automatically**, when Pesto last checked, and a **Check Now** button.
- When a check you start finds an update that installs by itself, a notice under the menu bar says it is ready; click it to restart now.
- While an update is waiting, the menu bar menu and General offer **Restart to Update** and **What's New**.

### Changed
- Pictures wider or taller than a card are shown whole over a blurred copy of themselves, not cropped. ([ADR 0015](decisions/0015-cards-colors-and-menus.md))

## [1.4.0] - 2026-11-07
### Changed
- The shelf is solid by default. The translucent Liquid Glass look, the earlier default, is an option in Settings, Appearance. ([ADR 0013](decisions/0013-appearance-and-shelf-position.md))
- Short text clips and link hosts lead in prominent sizing; cards covered during screen sharing show clear kind and age badges.
- New backup passphrases need twelve characters and pass a strength check.

### Added
- Copy Recognized Text from any picture clip, in its card menu or hover card.
- Paste As and Copy As turn structured text into formatted JSON and Markdown.
- Paste import keeps Paste boards as collections and imports recent history up to capacity.

## [1.3.0] - 2026-11-05
### Changed
- Search filters: Today and Yesterday are chips; a More menu holds the last 7 and 30 days, the last hours and any recent day. Format and From list every language and app in your history. Ask understands exact dates.
- Typing on the shelf without ⌘F counts every key, including after a pause.
- The clip menu leads with Paste and Paste as Plain Text. The shelf opens on All again after 90 seconds closed.
- A clip in a collection shows when you first copied it, so a paste does not change it.
- Settings: General is grouped into Shelf, Copy and paste and Floating window.

## [1.2.0] - 2026-11-02
### Added
- Multi-device sync through encrypted folders (off by default). ([ADR 0017](decisions/0017-multi-device-sync.md))
- Dedicated importers for eleven clipboard managers, any CSV, JSON or text file, and Raycast snippets.
- Decode JWT from a card; lone emojis and symbols get glyph cards; `{{clipboard}}` and `{{uuid}}` snippet placeholders.

### Changed
- Settings → Data: backup is a switch, *Back up this Mac*, under a line that says your clips stay on this Mac and what the
  backup is doing. The fourth tile shows the time of the last backup, or *Needs you* when the last run could not save.
  *Restore from Backup…* counts what it would add before you confirm. ([ADR 0012](decisions/0012-settings-and-shortcuts.md))

## [1.1.0] - 2026-10-28
### Added
- Smart Snippets: fill-ins that Pesto asks for when you paste, and suggestions for look-alike text you paste over several days.
- Shelf app chips show the app icon and open in place on hover.

## [1.0.1] - 2026-10-26
### Changed
- Signed with a Developer ID and notarized.
- Shelf suggestions above the clip grid; refined spacing during search.

## [1.0.0] - 2026-10-23

The first release. Nothing has shipped before, so this lists what Pesto does, not edits to earlier drafts. The early
commit history was condensed into a few commits before the repository went public; this file and `decisions/` record why.

This build is signed with a self-signed identity, not an Apple Developer ID, so macOS asks you to choose *Open Anyway*
once (`docs/guide/getting-started.md`). Check the download against the SHA-256 on the release page.

### Added
- Ask Pesto: a question typed into search is answered from your clips, on your Mac with Apple Intelligence where available, and by plain rules where not. Describe Image gives a picture a description (macOS 27 with Apple Intelligence).
- A GIF copied from Chrome, Arc or Edge plays on its card: Pesto fetches the GIF the browser pointed to when Link Previews are on.
- The disk image shows Pesto, a dotted arrow and Applications; opened from the image or Downloads, Pesto offers to move itself to Applications.
- Save Image to Downloads (⌘S on the focused picture, or the card's menu), Copy As on a colour (HEX, RGB, HSL, SwiftUI, NSColor), and a shelf position setting, Bottom or Top, chosen from two small pictures (Settings, Appearance).
- Paste One by One (⇧⌘P): select clips and press it, and each plain ⌘V in any app pastes the next one. Paste All (⌘P) joins the selected text clips and pastes them at once.
- Undo and redo (⌘Z, ⇧⌘Z) for deletes and changes to clips, collections and snippets, and for imports. A bar offers Undo after a delete. The last 20 actions are kept in memory, still encrypted, and forgotten when you lock, clear or quit.
- Export Collection… in a collection's right-click menu on the shelf, as well as in Settings.
- Import from Maccy, Alfred, CleanClip, PasteNow, CopyClip, PastePal, Pastebot, Clipy, Flycut and Unclutter, next to Paste and snippets files. Each reads a copy of the library, read-only.
- Snippets are edited in the list, with Insert chips and a live preview.
- A pasted secret leaves the clipboard after 30 seconds and stays off Universal Clipboard.
- Hide Clip Contents as a menu-bar item, a Shortcuts action and a Focus filter.
- Turn off any shortcut; three optional shortcuts for the floating window, pausing capture and hiding clip contents; a list of the shelf's keys. A combination macOS already uses is refused.
- A theme for dark mode, if you want one; Show Pesto in the menu bar can be turned off.
- Suggested snippets (starters, and text you paste often); *Import from another app* takes a Raycast snippets export as well as Paste.
- About Pesto is a window in the style of the website.
- Clipboard history shelf (⇧⌘V) with a horizontal row of cards.
- Encrypted backup to one file per Mac (passphrase or recovery key), and restore from any backup file.
- AES-256-GCM encryption at rest of clip content, previews, titles, notes, tags and search vectors.
- Masking of secrets (card numbers, API keys, tokens, password lines); the real text shows only through Show, after Touch ID or the account password.
- Perceptual-hash deduplication for picture clips (Hamming ≤ 5).
- Collections, including smart collections built from rules.
- Three-tier paste: Accessibility direct-write → keystroke synthesis → clipboard replace.
- Onboarding flow with Accessibility and Keychain permission steps.
- Retention policy (configurable; default 30 days).
- Quick-paste-last shortcut (⌥⌘V).
- Paste anywhere: a click on the shelf focuses a clip and a double click or Return pastes it; ⇧Return pastes plain text.
- Themes (Basil, Parmesan, Pine nut, Mortar), each with an app icon; a separate theme for dark mode if you want one.
- One *Ask for Touch ID again after* setting (1, 5, 15 or 60 minutes) for the history lock and every protected action.
- Settings search that takes you to the setting and highlights it; the encrypted backup carries your settings.
- Link previews and the cursor menu are off until you turn them on (Settings, Privacy and General).
- Copy Diagnostics in About: versions, your Mac model and which switches are on, with no clips, for a bug report.

### Known limits
- No sync between Macs and no iOS app: history stays on the Mac. One encrypted backup file per Mac can be restored on another.
- Builds are not signed with an Apple Developer ID yet, so macOS asks you to choose *Open Anyway* the first time.
- The ⌃⌥⌘V plain-text shortcut did not fire in one hand test and is under investigation.
- The cursor menu is for the mouse only: macOS gives a panel that never takes the keyboard no way to read arrow keys.
