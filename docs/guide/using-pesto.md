[← Pesto user guide](README.md)

# Using Pesto: the shelf, search and collections

Press **⇧⌘V** to open Pesto's shelf along the bottom of your screen, browse or search your clips, and paste straight into the app you were using.

## The shelf
![The Pesto shelf, a row of clip cards along the bottom of the screen.](../images/shelf-light.png)

Each card represents one clip: text, code, a link, a picture, a file or a color. Cards start directly with content and place a single footer line underneath: the **⌘** shortcut number, the source app icon and name, the age, and (on the focused card) the size such as "64 characters · 8 lines". Text cards show 6, 7 or 8 lines at Small, Medium and Large sizes, with a subtle dotted gap for blank lines.

Tailored card faces keep common copies scannable at a glance:
- **Symbols and emoji:** one to three emoji clusters fill the card; a single typographic symbol (`→`, `©`, `€`, `—`) shows its Unicode name below.
- **Structured text and code:** short headlines, Markdown headings/checklists/quotes, TSV/CSV/Markdown tables, diffs, terminal and shell commands, stack traces, JSON key-value cards, HTTP requests, IPv4/IPv6 addresses, hostnames, file paths, app deep links, ISO timestamps, cron expressions, checksums, UUIDs and Git SHAs.
- **Entities and smart links:** formatted faces for emails, phone numbers, tracking numbers, coordinates and dates, plus zero-network smart link cards with provider badges for GitHub (including self-hosted GitHub Enterprise PRs, issues and commits, with browser-copied link titles captured locally), Slack threads, Spotify, Maps, Zoom/Meet/Teams, YouTube, WhatsApp and more.
- **Snippets:** show fill-in names inline ("Guest, pesto night is on Friday or Saturday").

### Navigating, selecting and undoing
- **Move and paste:** **←** **→** move between cards, **Return** or double-click pastes, **⇧Return** pastes as plain text, **⌘C** copies without closing the shelf, **Esc** steps back or closes. Single-clicking focuses a card (a quiet hint reminds you to double-click at most three times, never after you have done it).
- **Hover preview and Quick Look:** hover a card or move to it with arrow keys for a larger preview with full text, link title, picture OCR (with a **Copy Text** button) or file path. Long previews scroll when you move the pointer inside. Press **⌘Y** for Quick Look.
- **Animated GIFs:** play inline when macOS allows auto-play (*System Settings → Accessibility → Display → Auto-Play Animated Images*, with Reduce Motion off); otherwise they show the first frame and animate on hover or focus.
- **Multi-select:** press **Space** (or **⌘**-click / **⇧**-click) to select clips. Each selected card shows its number, and clips paste and copy in that order. Once multi-select is active, clicking any card toggles it—even while searching—and **⌥Return** (or **⌥Space**) toggles the focused search result without leaving the search field (**⌘K** also offers *Select* / *Deselect*). **⌘A** selects every visible clip (while typing in search, **⌘A** does nothing on an empty field unless a filter chip narrows the clips; with text typed, the first **⌘A** selects the search text and the second selects all matching clips). Active filters and collection or Pinned switches keep off-screen selections intact and show the count (*3 selected, 1 not shown*), pruning only clips from a locked collection you leave. Locking history clears selection.
- **Delete and Undo:** press **⌫** to delete selected clips (or the focused clip); **Return** confirms, **Esc** cancels. Covered clips are referred to only as *a hidden clip*. Press **⌘Z** to undo (and **⇧⌘Z** to redo) deletes, edits, renames, notes, tags, colors, pins, collection changes, drag reorders, shortcuts, snippets and imports up to 200 clips. Pesto holds the last 20 actions in memory until you lock history, clear it or quit. *Clear History*, *Clear Everything*, expiring clips, temporary credentials and clips over 4 MB are final.

### Context menu, editing and dragging
Right-click a card (or press **⌘K**) for actions in one consistent order:
1. **Paste & Copy:** *Paste*, *Paste as Plain Text* (`⇧Return`), *Paste As* / *Copy As*, plus top-level *Paste as File* / *Copy as File* on pictures. Hold **⌥** for alternates: *Paste as File* on *Paste*, *Copy as Plain Text* (`⌥⌘C`) on *Copy*, and *Save Image As…* (`⌥⌘S`) on *Save Image*.
2. **Open & inspect:** *Show* / *Hide Again* (`⌘E`), *Quick Look*, *Open Link*, *Open With*, *Describe Image*, *Copy Recognized Text*, *AI Actions* and *Share…* (when eligible).
3. **Organize:** *Pin*, *Move to Collection* (ending with *New Collection…*, which creates and files in one undoable step; smart collections never take manual drops), an inline Finder-style *Color* dot row (or *Color* submenu under VoiceOver / *Differentiate Without Color*), *Rename*, *Edit* (`⌘I`) on editable clips or *Show Details* (`⌘I`) on pictures, files and covered clips, *Paste Shortcut* and *Set Expiry*.
4. **Privacy** and **Delete** (always last and separated).

With multiple clips selected, the menu acts on all of them as one undo step: *Paste One by One* (plus *Paste All* and *Copy* when every selected clip is text), *Show*, *Pin*, *Move to Collection*, *Color*, *Set Expiry*, *Mark as Sensitive* (skipping hidden secrets with a count), *Treat as Secret* and *Delete*. *Not a Secret* stays one clip at a time behind Touch ID.

- **Clip window (`⌘I`):** opens above the shelf with title (click to rename), card preview, source app, device name (for synced clips), chips for Pin, Collection, Color, Paste Shortcut, Expiry and Sensitive/Secret, tags (`+ Tag`) and note. On text, code, link and color clips (**Edit**), the cursor opens straight inside the text with live auto-save on blur, **⌘S**, **⌘Return**, **Esc** or **⌘W** (clearing all text restores the previous text; formatted clips become plain text on edit; conflicts or save errors keep the window open with a reason; clips over 512 KB are view-only). Hidden secrets and blurred clips can be revealed inside the window with **Show** (after Touch ID for secrets) and edited in place.
- **Make Snippet… (`⌥⌘/`):** select changing words inside the Clip window and choose *Make Snippet…* (or *Make Question* in the text context menu) to convert the clip into a pinned snippet in place, using your selection as the default value. Apple's on-device model names the question when available; otherwise Pesto infers a name from the value type. Removing the last question keeps the clip pinned as plain text with an Undo notice. Secrets cannot become snippets.
- **Drag and drop:** drag clips (single or multi-selected) into apps, Finder or Desktop (pictures write directly to the destination via file promises with zero temporary copies). Unrevealed secrets, credentials, covered clips and locked-collection clips reorder and file safely inside Pesto but cannot be dragged out to other apps; revealed secrets transfer in memory with no file, dragging is blocked while screen sharing or hiding clip contents, and *Strip photo metadata when dragging out* (*Settings → Privacy*, off by default) removes GPS, camera, date and author metadata from photos dragged into other apps.
- **Save Image (`⌘S`):** saves pictures to Downloads (or *Settings → General → Save pictures to*) without overwriting existing files. Hidden or covered pictures cannot be saved.
- **Color formats:** Pesto recognizes `#RGB`, `#RGBA`, `#RRGGBB`, `#RRGGBBAA`, `rgb()` and `hsl()` (not 4-letter hashtags like `#cafe`) and offers **Copy As** for HEX (with or without `#`), RGB, HSL, CMYK, OKLCH, SwiftUI `Color`, `NSColor`, `UIColor`, CSS variable and Tailwind class.
- **Open With:** detects phone numbers (Call), emails (Compose), street addresses and coordinates (`37.7749, -122.4194` or DMS → Open in Maps), dates (**Add to Calendar** via `.ics`, needing no calendar permission), verified tracking numbers (UPS, USPS, FedEx, DHL; FedEx/DHL/20-digit USPS require the carrier name in text) and embedded web links.

## Search
[Watch a search](https://copypesto.net/features/#find). Typing “gate” finds a boarding pass because the picture says “Gate B7.”

![The shelf narrowed to matching clips as a search is typed.](../images/search.png)

Start typing anywhere on the shelf to filter. Search inspects the first 500 characters of each clip, custom titles, notes, tags, visible non-secret card labels (such as *Em Dash*, *UPS*, *YouTube* or *WhatsApp*), link page titles and site names, and picture text (OCR, once loaded; hidden secrets' OCR is excluded). Copied files match by name and path. Queries over eight characters also run on-device semantic search in English.

- **Filter chips:** narrow by kind, **Sensitive** (secrets and marked-sensitive clips, ready for **⌘A** + delete), time (*Today*, *Yesterday* or *Date*: 7/30 days, recent hours, or specific days in the past two weeks), **Format** (Markdown, JSON, detected languages with counts), **From** (source app with counts) and **Other Devices** (Universal Clipboard copies). Press **Tab** / **⇧Tab** from the search field to walk chips and the empty-state recovery buttons (*Clear Filters*, *Search All Clips*, *Clear Search*).
- **Keyboard tokens (`@`):** type `@` for autocomplete tokens: `@sensitive`, `@pinned`, `@snippets`, `@today`, `@yesterday`, `@week`, `@month`, `@link`, `@image`, `@code`, `@file`, `@color`, `@text`, `@remote`, `@marked`, color marks (`@red`, `@orange`, `@yellow`, `@green`, `@blue`, `@purple`, `@pink`, `@teal`, `@brown`, `@graphite`), `@app:` / `from:`, tags (`@work`) and languages (`@swift`; prefixes like `@javas` match JavaScript, full names like `@java` match exactly).

## Collections
![The shelf with a collection chip in its header.](../images/collections.png)

- Click **+** in the chip bar (or drop a clip onto **+**) to create a collection with a name, icon and color.
- Switch collections with **⌘[** and **⌘]**; cycle app chips with **⌥⌘[** / **⌥⌘]** (or **⌥⌘←** / **⌥⌘→**).
- The shelf remembers your active collection and filters for 90 seconds, then resets to *All* (or the frontmost app's assigned collection).
- Clips inside a collection keep their manual order and original copy timestamp when pasted; only *All* moves pasted clips to the front. Drag cards to reorder.
- **Smart collections** populate automatically from rules built in *Settings → Collections* (which also suggests collections from your history).
- Right-click any collection chip to **Lock Collection** behind Touch ID ([Locking one collection](privacy-and-security.md#locking-one-collection)), edit, duplicate, delete (keeps the clips) or **Export Collection…**. Exports write an unencrypted `.pesto` file (up to 1,000 newest clips, up to 4 MB per clip; secrets, password-manager copies, clips still being checked, sensitive or explicit clips and file clips are excluded with a count). Import `.pesto` (or legacy `.json`) files via the chip menu, **+**, *Settings → Collections → Import…* or by opening the file.

## Colors
Assign one of ten colors from a card's inline **Color** dot row (Red, Orange, Yellow, Green, Blue, Purple, Pink, Teal, Brown, Graphite). Colored cards show a top color tab (and a subtle wash on text cards, or a footer dot on others). With *Differentiate Without Color* on, each color displays a distinct shape (circle, triangle, square, diamond, hexagon, star, heart, drop, cross or crescent). Colors work on multi-select, undo with **⌘Z**, filter in smart collections and sync across devices.

## Pinning
[Watch a pinned clip paste in Title Case](https://copypesto.net/features/#organize).

Pin clips to exempt them from retention limits and *Clear History*. A **Pinned** chip appears beside *All* whenever you have pinned clips (excluding snippets, which live in *Snippets*). Assign up to nine pinned clips global instant-paste shortcuts (**⌃1**–**⌃9**) from their menu.

## Pasting
[Watch three clips paste one by one](https://copypesto.net/features/#shelf), in the order they were picked.

- **Direct paste:** **Return** or double-click pastes; **⇧Return** pastes plain text; **⌘1**–**⌘9** paste the first nine cards; **⌃⌥⌘V** pastes the current clipboard as plain text; *Paste the previous copy* can be bound in *Settings → Shortcuts* (it was ⌥⌘V before; existing installs keep it).
- **Blurred and covered clips:** **Return**, **⌘1**–**⌘9** and double-click paste without revealing the preview. Revealing always requires choosing **Show** (card button, menu or VoiceOver). While covered for screen sharing, cards show only their **⌘** number, one-word kind and age.
- **Copy Recognized Text:** copies the full OCR text of a picture (up to 100,000 bytes) as a new text clip at the front of the shelf, leaving the picture untouched. Unavailable on hidden secrets or covered clips.
- **Paste As / Copy As (40 transforms):** case conversions (lowercase, UPPERCASE, Title Case, Sentence Case, camelCase, PascalCase, Slug-Case), line sort/dedupe, *Fix Broken Lines* (joins PDF/OCR line wraps and hyphenated words), *Clean AI Formatting* (straightens curly quotes, long dashes, ellipses and invisible characters while keeping emoji/script joiners), JSON minify/pretty-print, CSV/TSV-to-JSON, rich-text-to-Markdown, Base64/URL/HTML encode & decode, JSON/backslash/Unicode escape, regex escape, shell quoting, tracking-parameter stripping and MD5/SHA-256 hashes (including Plain Text above, 40 transforms in all). Context-specific **JSON** and **Markdown** items appear first when eligible (skipped on hidden/covered clips and payloads over 1 MB text / 128 KB HTML / 32 KB RTF).
- **Paste as File / Copy as File:** writes text, code, links, colors or pictures to a named temporary file for file pickers or attachments (unavailable on hidden, covered or file clips).
- **Cursor menu & floating window:** enable the compact mouse-only 5-clip cursor menu in *Settings → General*. Open the always-on-top **floating window** from the shelf toolbar or menu bar (opens on the active app's display; clicks paste, or copy when *Paste from the floating window* is off).
- **Paste One by One (`⇧⌘P`):** queues selected clips—or lines/spreadsheet cells via *Paste Lines One by One* / *Paste Cells One by One*—in the order you picked them, so each plain **⌘V** pastes the next item (without Accessibility, the shelf shortcut advances the clipboard). Choose **Then: Tab** or **Then: Return** on the status panel to move between form fields automatically (release **⌘** between pastes). Hidden clips stay hidden on the panel and clear from the clipboard after 30 seconds.
- **Paste All (`⌘P`) & multi-copy (`⌘C`):** joins selected text clips in the order you picked them and pastes or copies them together—single-line clips join with a newline (`\n`), multi-line clips join with a blank line (`\n\n`). Nothing new is saved on Paste All.
- **Double-copy append:** press **⌘C** twice quickly to append the second copy to the first (enable in *Settings → General*; requires Accessibility).

## AI actions (optional)
[Watch a team update get summarized and pasted](https://copypesto.net/features/#ai).

Right-click a text clip (or press **⌘K**) for *Summarize*, *Concise*, *Key Points*, *Professional*, *Translate* (into English, or English into Spanish) and *Extract*. Picture cards add **Describe Image** on macOS 27. All AI actions run locally via Apple Intelligence (macOS 26+ for text, macOS 27+ for images) with no account, key or network requests. They stay hidden on unsupported Macs, grayed out with instructions where setup is needed, and disable cleanly via *Settings → General → Apple Intelligence*.

Long texts show how many characters fit the context window. **Summarize** and **Key Points** step through long text in chunks on demand ("Read the next part?", up to 100,000 characters), supporting *Cancel*, *Try Again* and *Combine Into One Summary* at the end.

## Files
Copying files in Finder stores their paths as one clip without reading or duplicating file contents. Cards show the icon or thumbnail (for pictures and PDFs), name, folder and missing-file status. Dragging a multi-file clip out drags the first file. Standalone PDFs and SVGs (such as Preview or vector-app copies) store as picture clips and paste back with their original type.

## Snippets
A snippet is a pinned clip containing `{{tokens}}` that expand at paste time. Manage snippets in *Settings → Snippets* or convert repeated clips directly. Non-snippet clips containing braces (such as `{{Function.JQ(...)}}` or template code) always paste verbatim.

![The snippet editor with a text that asks two questions: the questions tinted in the text and listed under When you paste, and a checkbox to claim a shortcut.](../images/settings-snippet-fields.png)

- **Automatic fills:** `{{date}}`, `{{time}}`, `{{datetime}}`, `{{isodate}}`, `{{weekday}}`, `{{date:dmy}}`, `{{date:mdy}}`, `{{date+Nd}}` / `{{date-Nd}}`, `{{clipboard}}`, `{{selection}}`, `{{uuid}}`, `{{app}}` and `{{cursor}}`.
- **Interactive fill-in questions** (open a compact prompt over your active app):

| Token | What it asks |
|---|---|
| `{{input:Customer name}}` | Single-line text field |
| `{{input:Notes multiline}}` | Multi-line text box |
| `{{input:Customer name default="Acme"}}` | Single line with quoted default value |
| `{{choice:Greeting options="Hi|Hello|Dear"}}` | Picker from pipe-separated options |
| `{{optional:P.S.}}Thanks again!{{/optional}}` | Toggle (off by default) to include or drop text |

![The prompt a snippet shows when it asks for a name, a choice, a note and an optional paragraph.](../images/fill-in-prompt.png)

Repeated labels ask once. Press **Return** (or **⌘Return** inside multi-line boxes) to paste, **Tab** to move rows, **Esc** to cancel. Unknown or malformed tokens paste literally. Claim the next free **⌃1**–**⌃9** shortcut right in the editor. Pesto remembers your last non-secret fill-in values encrypted with the snippet (disable and erase in *Settings → Snippets → Remember fill-in values*).

When you copy three or more near-identical clips across at least two days and paste one, Pesto offers *Make Snippet…* (with optional on-device *Suggest Names*); for identical repeated pastes, it offers a paste shortcut instead. Raycast and TextExpander fill-in exports import directly into these tokens.

## Ask Pesto
Type a natural-language query such as “the invoice link from last week” in search and click **Ask** or press **⌘Return** (green when your text reads like a question; offered on empty results too). Pesto translates it into editable type, date and keyword filters—supporting exact and rolling ranges (*last 3 hours*, *30 minutes ago*, *on Nov 3*, *last Thursday*, *between Nov 1 and Nov 3*). Uses Apple Intelligence when enabled and local rules otherwise. Nothing leaves your Mac.

## Shortcuts, Spotlight and the menu bar
- **Shortcuts & Spotlight:** Pesto registers App Shortcuts (*Open Pesto*, *Search Pesto*, *Copy from Pesto*, *Copy Text to Pesto*, *Hide Clip Contents*) accessible from Shortcuts and Spotlight ([Automation](automation.md)).
- **Menu bar icon:** opens the shelf, floating window and Settings, plus *Pause Capturing*, *Hide/Show Clip Contents*, *Stop Pasting One by One*, *Clear History* (5 minutes, 1 hour, today or unpinned outside collections), *Check for Updates…* / *Restart to Update* and *About Pesto*.

---

[← Moving from another app](moving-from.md) · [User guide](README.md) · [Pesto on iPhone and iPad →](iphone-and-ipad.md)
