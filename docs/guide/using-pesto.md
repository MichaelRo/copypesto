# Using Pesto: the shelf, search and collections

On iPhone and iPad, drag a clip before or after another in an unlocked manual collection to change its order.
VoiceOver offers **Move Earlier** and **Move Later** on the clip. You can undo a move.
On iPhone and iPad, tap the Paste icon to bring in the current copy. Tap an active collection or Pinned chip again
to return to All. Tap an active search filter to clear it, or use its arrow to choose another date or source app.
Touch and hold the plus button to create a note or snippet. In Snippets, **New Note** saves the note in All.

A clip can show its source app when Pesto has that information. Open its details to see the device that
synced it when Pesto knows the device name.

To file a clip on iPhone or iPad, drag it onto a manual collection’s chip or its row in the iPad sidebar.
Hold the clip near an edge of the chip row to scroll to more collections. On iPad, drag an eligible clip into
another app that accepts its content. Clips in locked collections can only be dragged within Pesto.

## The shelf
![The Pesto shelf, a row of clip cards along the bottom of the screen.](../images/shelf-light.png)

Press **⇧⌘V** to open the shelf. Each card is one clip: text, code, a link, a picture, a file, or a color. A card shows
a preview, the app it came from, and when.

One to three emoji clusters (🍝, 🎉🚀, a flag) fill the card large and centered, and a single typographic symbol (→, ©, ✓, €, —) adds its Unicode name caption underneath. Other clips get tailored card faces too — short headlines and two-line notes, mini tables for TSV/CSV/Markdown tables, Markdown headings, checklists and quotes, code diffs, terminal commands, stack traces, JSON key-value cards, IPv4 addresses, UUIDs and Git SHAs, smart entity cards (email, phone, tracking, coordinates, dates), and zero-network smart link cards with provider badges (GitHub, Maps, Zoom/Meet/Teams, YouTube, Spotify, Slack, WhatsApp and more). A snippet's card shows what it will ask or fill in by name ("Guest, pesto night is on Friday or Saturday").

A text clip shows its paragraphs, with a slim dotted gap for a blank line. A card has no header: the clip starts at the top, and one line at the foot says where it came from (the app's icon and name) and how long ago, after its ⌘ number. The clip's size, such as "64 characters · 8 lines", joins that line on the card you are looking at. A card shows 6, 7 or 8 lines at the Small, Medium and Large sizes.

- **← →** move between clips, **Return** pastes the selected clip, **Esc** closes the shelf.
- **Start typing** to search. Search matches the first 500 characters of each clip, its title, note and tags, visible non-secret card labels (such as Unicode symbol names like *Em Dash*, tracking carriers like *UPS*, and smart-link provider names like *YouTube* or *WhatsApp*), a link's page title and site name, and the text inside pictures; search by meaning works in English.
- When nothing matches, the shelf says so. If filters are on, it names them ("Nothing matches “invoice” with Image and Today on.") and **Clear Filters** turns them off and keeps what you typed. In a collection or in Pinned, **Search All Clips** leaves it, turns off the app filter and looks for the same words in the whole history. Otherwise **Clear Search** empties the field. From the keyboard, Tab (or Shift-Tab) in the search field walks the filter chips and ends on this button; Return presses it.
- **Space** selects a clip so you can act on several at once (for example paste them together). **⌘A** selects every clip currently shown, so you can filter first and then delete or paste them all. A search or a filter keeps what you selected, and the bar says how many it hides: *3 selected, 1 not shown*. What you do then applies to all three. Switching collections or locking the history ends the selection. While you are typing in the search field, the first ⌘A selects the text you typed and a second ⌘A selects every clip shown. Cut, copy, paste and undo (⌘X, ⌘C, ⌘V, ⌘Z) work on the text there too.
- **⌫** deletes the selected clips, or the focused one when none is selected; Return confirms and Esc keeps them. The question names the clip, or the selected ones a search hides. A covered clip is only called *a hidden clip*.
- **Undo.** After a delete a bar reads *Deleted 3 clips* with an **Undo** button, and **⌘Z** takes back the last delete or change; **⇧⌘Z** does it again. It covers deleting clips and collections, renaming, notes, tags, icons, moving a clip to a collection (also by dragging), pinning, paste shortcuts, the sensitive mark, a dragged card's place, creating, editing, duplicating and reordering collections, adding or editing a snippet, editing a clip's text, and an import. In *Settings* the Edit menu's *Undo* does the same, and names the action. Pesto remembers the last 20 actions, only until you lock the history, clear it or quit. *Clear History* and *Clear Everything* are final, and so is deleting a clip that expires on its own, a hidden password or a very large clip; the question before a delete says which it is.
- In search, **Return** pastes the focused result (the first one to start with), and **⌘Return** asks Pesto, and the arrow keys **←** **→** **↓** **↑** move through the
  results.
- A clip the sensitive-content filter blurs pastes like any other: **Return**, **⌘1** to **⌘9** and a double click paste
  it without showing it, so you can paste a link without seeing the picture that comes with it. Showing it is always
  your choice: the **Show** button on the card, **Show** in its menu (**⌘K** opens it from the keyboard), or the *Show*
  action for VoiceOver. While the shelf is covered for a screen share, each covered card still shows its **⌘** number,
  its kind as one word and its age, so you can paste "the third one" without showing anything else.
- A clip you have titled shows that title above its content; on a link, the page's own title stays beneath it. A hidden secret keeps its title too, so you can tell your tokens apart.
- Hover a clip for a moment, or move to it with the arrow keys, to see a larger preview with the whole text, a link's title, a picture's text or a file's path, and one line of facts. On a picture that has text in it, the card has a **Copy Text** button for the whole text. It closes when you move away, or on Esc; a long clip scrolls inside it when you move the pointer into it, and Quick Look shows it whole. A click focuses a card; a double click pastes it, and ⌘-click or ⇧-click selects it.
- Animated GIFs play in the shelf when your Mac allows it (System Settings → Accessibility → Display → Auto-Play Animated Images, and Reduce Motion off); otherwise they show their first frame and play while you hover or focus them.
- Right-click a clip for its menu, in one order: paste and copy (with *Paste As* and *Copy As* for the formats, plus *Paste as File* and *Copy as File* at the top level for pictures), then
  open (*Show* / *Hide Again* `⌘E`, *Quick Look*, *Open Link*, *Open With*, *Describe Image*, *Copy Recognized Text*, *AI Actions*, and *Share…* when allowed), then organize (*Pin*, *Move to Collection*, an inline Finder-style *Color* dot row — or a *Color* submenu under VoiceOver or *Differentiate Without Color* — *Rename*,
  *Show Details* `⌘I`, a paste shortcut, an expiry), then *Privacy*, and **Delete** last and alone. Hold **⌥** while the
  menu is open for alternates: **Paste as File** on *Paste*, **Copy as Plain Text** (`⌥⌘C`) on *Copy*, **Save Image As…**
  (`⌥⌘S`) on *Save Image*, and **Edit Text** (`⌥⌘I`) on *Show Details*. *Move to
  Collection* ends with **New Collection…**, which names a new collection and puts the clip in it in one step (⌘Z takes
  both back). You can also drop a clip on the **+** in the collection bar. A smart collection never takes a clip by hand.
  With several clips selected, *Color*, *Pin*, *Move to Collection* and the *Privacy* actions *Mark as Sensitive* and
  *Treat as Secret* in the menu and in the bar act on all of them, each as one Undo step. A hidden secret is left out of
  Mark as Sensitive, and Pesto says how many it left out. *Not a Secret* stays one clip at a time, behind Touch ID.
- **Show Details** in a clip's menu, or ⌘I on the focused card, opens the *Clip* window above the shelf: its title (click to rename), the clip drawn as its card with when and where it was copied in the card's foot, then a row of chips and its note. The chips are Pinned, the collection and its color. The paste shortcut, the expiry and Sensitive or Secret appear only while they apply. Then come its tags and *+ Tag*; click a chip to change it. The ••• button gives the clip a paste shortcut or an expiry, marks it sensitive or treats it as a secret. Each detail is saved as you change it, and ⌘Z on the shelf takes it back.
- **Edit Text** (hold **⌥** on *Show Details* in a text, code, link or color clip's menu, press **⌥⌘I** with the menu open, or click into the text inside the *Clip* window) opens the same window with the cursor in its text. There is no Save button: the text is saved when you click elsewhere, on ⌘S (the window stays open), and when the window closes with Esc, ⌘W, ⌘Return or its close button. The clip keeps its title, note, tags, collection, pin and place, and ⌘Z on the shelf brings the old text back. Emptying the text puts the old one back. If the clip changed while you typed, or the edit can't be saved, the window stays open and says why; Esc again closes it without saving. A formatted copy becomes plain text when you edit it. The new text can be one another clip already has; both clips stay, and copying that text again moves the one you used last. A hidden secret or blurred sensitive clip can be revealed right inside the Clip window with **Show** (after Touch ID or your password for a secret) and then edited in place; a clip covered for screen sharing offers nothing, and a clip over 512 KB is not offered.
- **Make Snippet…** in the Clip window turns the words you selected into a question: the clip becomes a snippet in place, pinned and in *Snippets*, with its note, tags and collection, and the window stays open on it. The selected words become the question's starting value. Apple's on-device model names the question when it is available; otherwise Pesto names it for what you selected (a date, an email, a phone number, a link, an amount, a number) or calls it *question*, and the name is selected so you can type a better one. *Make Question* in the text's right-click menu and ⌥⌘/ do the same. ⌘Z on the shelf takes the whole change back. A snippet is edited in the same card: its questions and fills are tinted, *Insert* in the card's foot adds a question or a fill from the Mac, and *When you paste* under the card lists what it asks. It saves like any text. Removing the last question saves too: the clip stays pinned as plain text, and the window says *No longer a snippet* with *Undo*. A secret offers no Make Snippet. A picture or a file shows as large as the window allows.
- Drag a clip straight into another app, or onto the Desktop or a Finder window, where text and pictures arrive as files. Masked secrets and sensitive clips can be dragged inside Pesto to reorder or file them without exposing plaintext; dragging one to another app transfers it in memory without writing a temporary file and is blocked while the screen is shared or clip contents are hidden.
- **Save Image** (also ⌘S on the focused clip; hold **⌥** in the menu for **Save Image As…** to choose the name and folder) writes a picture to your Downloads folder, or the folder you chose in Settings → General → Save pictures to, under its title, or
  "Pesto picture" and the date, and never replaces a file already there. A covered or hidden picture is not saved. A color
  card has **Copy As**: HEX (with or without #), RGB, HSL, CMYK, OKLCH, a SwiftUI `Color`, an `NSColor`, a `UIColor`, a CSS variable (`--color-2f7a49: #2F7A49;`) or a Tailwind class (`bg-[#2F7A49]`). Pesto recognizes `#RGB`, `#RGBA`, `#RRGGBB` and `#RRGGBBAA`, and `rgb()` and `hsl()` with commas or spaces, as colors; a four-letter hashtag such as `#cafe` is not one.
- **Open With** appears for text that contains something actionable: a phone number (Call: a North American number, or any number that starts with +), an email (Compose), an address (Open in Maps), a date (**Add to Calendar**, which opens a calendar file so Calendar asks you; Pesto needs no calendar permission), a carrier tracking number (**Track with UPS, USPS, FedEx or DHL**, opened in your browser; most numbers are checked by their check digit, so a typo is usually not offered, and a FedEx, DHL or 20-digit USPS number needs the carrier's name in the text), a place (**Open in Maps** for an address or for coordinates written as `37.7749, -122.4194`, with a semicolon or a space between, or in degrees, minutes and seconds) and web links inside text.

## Search
[Watch a search](https://copypesto.net/features/#find). Typing “gate” finds a boarding pass because the picture says “Gate B7.”

![The shelf narrowed to matching clips as a search is typed.](../images/search.png)

Type to filter. Longer queries (more than eight characters) also find clips that *mean* something similar, not only
ones that contain the words. This runs on your Mac.

- The **Sensitive** chip in the filter bar shows only sensitive clips: the ones Pesto hid as secrets (cards, keys, passwords) and the ones marked sensitive. Press **⌘A**, then the trash button, to delete them all.
- Type `@` in the search field for keyboard filter tokens and autocomplete hints: `@sensitive`, `@pinned`, `@snippets`, `@today`, `@yesterday`, `@week`, `@month`, `@link`, `@image`, `@code`, `@file`, `@color`, `@text`, `@remote`, `@marked`, and `@app:` (or `from:`), as well as `@work` for a tag or `@swift` for a detected language. The **Format** menu (Markdown, JSON and the languages in your history, with counts) puts `@markdown`, `@json` or `@python` in the search field for you: Markdown text, anything that is one JSON object or array, and code in the language it detected. A language matches by its first letters, so `@javas` finds JavaScript, and a whole name finds that language alone (`@java`).
- While searching, chips let you narrow by kind, time (*Today* and *Yesterday*, and a *More* menu: 7 and 30 days, the last hour or few hours, or a day from the last two weeks) or the app a clip came from (a *From* menu that lists every app with its count); the *Format* and *From* chips read *Any* and *Any app* until you choose one, and each group has a caption, and the clear button sits inside the search field. With *Keep copies from other devices* on (Settings →
  Privacy), an **Other Devices** chip shows only what you copied on your iPhone or another Mac.
- Screenshots and photos are searchable by the text inside them (search uses the first 500 characters Pesto reads, once the card has finished loading, while Copy Recognized Text copies up to 100,000 bytes of it; a picture that holds a hidden secret is not searchable by its text). A copied file is found by its path and name, not by what is inside it.

## Collections
![The shelf with a collection chip in its header.](../images/collections.png)

Collections keep related clips together.

- Click **+** in the chip bar to create one without leaving the shelf. Pick a name and an icon; Pesto gives it a color you can change later.
- **⌘[** and **⌘]** switch between collections while the shelf is open. **⌥⌘[** and **⌥⌘]** (or **⌥⌘←** and **⌥⌘→**) step through the app chips, one app at a time and then back to all apps.
- The shelf remembers the collection and filters you left it in for 90 seconds. Reopen it later and it starts on *All* (or on the collection of the app in front, if you gave it one).
- A collection keeps its clips where they are: pasting or copying a clip does not move it inside the collection, only in *All*, which follows what you used last. Inside a collection the age under a card's title is when you first copied the clip, so a paste does not change it either. Drag a card to put it where you want it.
- **⌘1 to ⌘9** paste the first nine clips, the number shown on each card.
- **⌘K** opens the actions of the clip you have selected with the arrow keys (Copy, Rename, Add Note, Move to Collection and the rest), the menu a right-click shows. Arrow keys move in it and Return runs the highlighted row.
- On one of several selected clips the menu acts on all of them. It starts with how many there are, offers *Paste One by One* (and *Paste All* and *Copy* when all are text), Show, Pin, Move to Collection, Color, Set Expiry, Privacy and Delete, and leaves out what suits one clip only. The **Show** button on a selected card shows the others too.
- *Smart collections* fill themselves from rules you set, for example "all links from Safari this week". Build them
  in *Settings → Collections*, which can also suggest collections based on what you copy.
- Right-click a collection chip to lock it behind Touch ID or your password (see [Locking one collection](privacy-and-security.md#locking-one-collection)), or to edit, duplicate, export or delete it. *Export Collection…* writes a `.pesto` file you choose: its text and pictures (up to 4 MB a clip), without any secret, hidden clip or file clip (a file is only a path), and it says how many it left out. Send it to anyone with Pesto; opening it asks "Import this collection?" before anything is added. To import one yourself, right-click a collection chip or the **+** button on the shelf and choose *Import Collection…*, or use *Settings → Collections → Import…*; both also take the plain `.json` files earlier versions wrote. A file holds at most 1,000 clips (the newest), and an import adds the clips as new, so Pesto tells you first if that would push your oldest clips out of your limit. The file is not encrypted. Deleting a collection does not delete its clips.

## Colors
Right-click a clip and pick one of ten colors from the inline **Color** dot row (or the **Color** submenu under VoiceOver or *Differentiate Without Color*): Red, Orange, Yellow, Green, Blue, Purple, Pink, Teal, Brown or Graphite. The
colors mean what you want them to mean. A colored card carries a short tab of its color on its top edge, so you can find it
along the shelf. On a text card it also takes a light wash of the color, and a card without the wash shows a dot of the color in
its line of facts instead. Pictures and colors always show the tab, and a selected card shows its tab and sets the wash aside. With
*Differentiate Without Color* on (*System Settings → Accessibility → Display*) every colored card shows the dot, as a shape: a
circle, triangle, square, diamond, hexagon, star, heart, drop, cross or crescent.

Coloring several
selected clips colors them all, **⌘Z** takes a color change back, and *Remove Color* clears it. A smart collection can gather the
clips with one color ("Color is Red") or with any color. Colors sync and are backed up with your titles and notes. On iPhone
and iPad, touch and hold a card and choose **Color**.

## Pinning
[Watch a pinned clip paste in Title Case](https://copypesto.net/features/#organize).

Pin a clip to keep it forever: pinned clips and clips in collections are never removed by the retention limits or by *Clear History*. When you have pinned clips, a **Pinned** chip appears next to *All* in the chip bar. It lists every pinned clip, also those in a collection, except snippets, which have a collection of their own.
You can also give up to nine pinned clips their own shortcut (**⌃1** to **⌃9**) that pastes them instantly.

## Pasting
[Watch three clips paste one by one](https://copypesto.net/features/#shelf), in the order they were picked.

- **Return** or a double click on a clip pastes it into the app you were using. After a single click that only selects, a quiet line under the cards reminds you of this, at most three times, and never once you have pasted by double click.
- **⇧Return** pastes the focused clip directly as plain text (available for text, code, links and colors).
- **⌘C** copies the focused clip to the clipboard without pasting or closing the shelf.
- **⌘Y** toggles Quick Look for a larger view of the focused clip (text, picture, PDF, HTML or URL).
- **Paste the previous copy** directly with a shortcut you record in *Settings → Shortcuts* (it was ⌥⌘V before; a Mac that already used Pesto keeps that).
- **⌃⌥⌘V** pastes as plain text (if it does nothing, see *Shortcuts*: another app may own the combination).
- **Copy Recognized Text** is in the menu of a picture that has text in it. It copies all of the text Pesto read (up to 100,000 bytes), not only the first 500 characters. The text becomes a clip of its own at the front of the shelf (the same text again moves the clip you already have), and the picture stays where it is. A picture that holds a hidden secret, a covered or filtered one, and one from before this was kept and whose text is long have none; copy it again to get it.
- **Paste** and **Paste as Plain Text** head a clip's menu, with **Copy** and **Quick Look**, and show their shortcuts where the menu takes one (**⇧Return** for plain text; **⌘K** opens the menu from the keyboard). A floating window set to copy only has no Paste.
- **Paste As** is in the same menu. It transforms the clip first and pastes the result: case conversions (lowercase, UPPERCASE, Title Case, Sentence Case, camelCase, PascalCase, Slug-Case), line sorting and deduplication, Fix Broken Lines, Clean AI Formatting, JSON minifying, Base64, URL and HTML encoding and decoding, Escape and Unescape (JSON, backslash, Unicode), regex escaping, shell quoting, tracking parameter removal, cryptographic hashes (MD5, SHA-256) and more: 40 transforms in all, counting Plain Text, which has its own item above. *Fix Broken Lines* joins the lines of a paragraph copied from a PDF or a picture and mends words hyphenated across them. A compound split at its own hyphen, such as well-known, loses that hyphen. *Clean AI Formatting* turns curly quotes, long dashes, ellipses and invisible characters into what a keyboard types, and keeps the joiners an emoji or another script needs. **Copy As** has the same list and puts the result on the clipboard instead of pasting it.
- Two entries come first in Paste As and Copy As, and only when the clip fits. **JSON** indents a JSON document that was written on one line (keys stay in the order they had), or turns copied spreadsheet rows, comma or tab separated with a header row, into a JSON list with one object per row; every value is the text of its cell, so a zip code keeps its zero. **Markdown** writes text you copied from a web page, Word, Pages, Notes or Google Docs as Markdown: headings, bold, italic, links, lists and tables. A clip you hid and a covered clip show neither, nor does a very large one (over 1 MB of text, 128 KB of web formatting or 32 KB of document formatting); if a conversion cannot be made, nothing is pasted.
- **Paste as File** and **Copy as File** write a text clip, code snippet, link, color or picture to a temporary file (named after the clip's title, or `Pesto clip` / `Pesto picture` with its timestamp) and paste or copy that file so you can paste it into a file picker, Finder window or attachment field. Hidden, covered and file clips show neither.
- The **cursor menu** (off by default; *Settings → General* turns it on): when you press ⇧⌘V while typing in a text field, a compact list of your last five copies opens
  next to the cursor. It is for the mouse only: arrow keys and Return go to the app you are typing in.
- The **floating window** (the window button in the shelf's toolbar, or the menu bar) is a small copy of the shelf that stays on top. It opens on the display of the app you are working in; the shelf does too, and falls back to the display under the pointer when no app window is in front. Click a clip there to paste it (or copy it, if you turned off *Paste from the floating window*).
- **Paste One by One.** Select several clips and press *Paste One by One* in the bar that appears (or **⇧⌘P**): the first pastes when the shelf closes, and each plain ⌘V in any app pastes the next. A small panel at the top right shows where you are, with Cancel; the menu bar has Stop Pasting One by One. Without Accessibility, the shortcut that opens the shelf (⇧⌘V unless you changed it) puts the next one on the clipboard, ready for ⌘V.
- **Paste Lines One by One** and **Paste Cells One by One.** A text clip with several lines, or a range copied from a spreadsheet, has these in its menu. Each line or cell becomes one clip of a stack, row by row, and blank ones are skipped. A hidden clip's parts stay hidden on the stack's panel and are cleared from the clipboard after 30 seconds, like any pasted secret.
- **Then: Tab or Return.** The stack's panel has a *Then* menu. Choose Tab or Return, and after each clip but the last Pesto presses that key in the app, so the next ⌘V lands in the next field or row. Pesto waits until you let go of ⌘ first, and presses nothing if you hold it for more than a second, so let go of ⌘ between clips: two ⌘Vs with ⌘ held both land in the same field. The choice is remembered. It needs Accessibility, like Paste One by One itself.
- **Paste All.** Select two or more text clips and press *Paste All* (or **⌘P**): they are joined with a blank line and pasted at once. Nothing new is saved.
- **Append.** Optionally, pressing ⌘C twice quickly
  appends the second copy to the first (turn it on in *Settings → General*; it needs Accessibility).

## AI actions (optional)
[Watch a team update get summarized and pasted](https://copypesto.net/features/#ai).

Right-click a text clip (or press **⌘K**) for *Summarize*, *Concise*, *Key Points*, *Professional*, *Translate* (into English, or English into Spanish) or *Extract*. They run on your Mac with Apple Intelligence: no
account, no key, nothing sent anywhere. They need macOS 26 or later. On a Mac that cannot run Apple Intelligence they are hidden.
Where a setting or a download would fix it, they are grayed out and the menu says why; *Settings → General → Apple Intelligence* shows whether this Mac is ready, and turns every AI
feature off with one switch. The model reads as much of a long text as fits its window; when it could not read all of it,
the answer says "Based on the first N of M characters." **Summarize** and **Key Points** on a text longer than that read it a part at a time: the first part comes at once, then the panel asks "Read the next part?" and each click is one more request on your Mac, never made ahead of the click. Each part's answer stays on screen under the characters it covers, *Cancel* ends the request in flight and keeps what was read, a part that fails offers *Try Again*, and after the last one *Combine Into One Summary* makes one more request over the part summaries. Pesto reads at most the first 100,000 characters, and what is left of the text is forgotten when you close the panel. Picture cards offer **Describe Image** on macOS 27 with Apple Intelligence.

## Files
Copy files in Finder and Pesto keeps them as one clip, however many you copied, and pastes them all back. It stores the
file's location, never its contents, so a big file costs nothing and nothing inside it is read. The card shows the file's
icon or a preview of it (a picture or PDF shows what is in it), its name and its folder. If the file has been moved or
deleted, the card says so. Dragging a group of files out of the shelf drags the first one.

A PDF or an SVG copied on its own (for example a selection from Preview, or a shape from a vector app) is kept as a
picture clip and pastes back as the original file type. PDFs and SVGs get a preview.

## Snippets
A snippet is a pinned clip whose text holds a `{{token}}`. Pesto fills the tokens in when you paste it, in any app.
Make one in *Settings → Snippets*, or from a suggestion.

![The snippet editor with a text that asks two questions: the questions tinted in the text and listed under When you paste, and a checkbox to claim a shortcut.](../images/settings-snippet-fields.png)

**Fills from the Mac** (no question asked): `{{date}}`, `{{time}}`, `{{datetime}}`, `{{isodate}}`, `{{weekday}}`,
`{{date:dmy}}` (day/month/year), `{{date:mdy}}` (month/day/year),
`{{date+3d}}` and `{{date-1d}}`, `{{clipboard}}`, `{{selection}}`, `{{uuid}}`, `{{app}}` (the app you paste into) and `{{cursor}}` (where the
caret lands afterwards).

**Questions asked when you paste.** A small panel opens over the app you are in, with a row for each:

| Token | What it asks |
|---|---|
| `{{input:Customer name}}` | One line of text. |
| `{{input:Notes multiline}}` | A box for several lines. |
| `{{input:Customer name default="Acme"}}` | One line, starting with a value. Put a value in quotes, so it can hold `|` or a single `}`. |
| `{{choice:Greeting options="Hi|Hello|Dear"}}` | A pick from the options, the first to start. |
| `{{optional:P.S.}}Thanks again!{{/optional}}` | A switch that keeps or drops the text between the tags (off to start). |

![The prompt a snippet shows when it asks for a name, a choice, a note and an optional paragraph.](../images/fill-in-prompt.png)

A label used twice asks once. Return pastes, **⌘Return** pastes from a box of several lines, Esc cancels, and Tab moves between rows.
The *Add Question…* menu in the snippet editor writes these tokens for you. Questions are tinted in the text and listed under *When you paste*, where each one can be renamed, given a starting value or options, or removed, while *Fill From Mac…* inserts the dates, the clipboard and the app name. A new snippet can claim the next free `⌃1`–`⌃9` shortcut with one checkbox. A snippet pasted one by one with a stack asks everything
before the first clip. If a token is misspelled or has no label it pastes as typed.

Pesto starts a field with what you typed last time. That is kept with the snippet, encrypted like its text, and turned off
(and erased) with *Settings → Snippets → Remember fill-in values*. A value that looks like a secret is never kept.

The iPhone and iPad keyboard has a search field for your clips. When a snippet asks for answers, use **Back** and
**Next** to review them, then tap **Insert**. Use the Pesto keyboard to place the cursor inside an inserted snippet.
AutoFill inserts the expanded text and iOS places the cursor.

**Snippets from your own clips.** When you have copied three or more clips that differ only in a few words (a name, an
order number) on at least two days, and you paste one from the shelf, Pesto offers *Make Snippet…*: the editor opens
with the shared text and a field where they differ. *Suggest Names* asks Apple's on-device model for better field names
(it needs Apple Intelligence: hidden on a Mac that cannot run it, grayed out with the reason where you can fix that).
For text you paste the same way over and over, Pesto offers a shortcut instead.

Snippets come in from Raycast and TextExpander exports: their fill-ins (`{argument}`, `%filltext`, `%fillpopup`, `%fillpart`) become
the tokens above.

## Ask Pesto
Type a sentence in the search field, such as “the invoice link from last week”, and click **Ask** beside the field or press **⌘Return**. Ask is there whenever you have typed something and is drawn in green when what you typed reads like a question; when a question finds nothing, *No results* offers **Ask Pesto** and Return asks too. Pesto turns it into filters (type and date) and keywords, and you can adjust the chips afterwards. With Apple Intelligence on, the on-device model reads the question; without it, Pesto uses simple rules for words like *link*, *picture*, *today* and *last week*. Dates can be a preset (today, last week, last 30 days) or exact: *last 3 hours*, *30 minutes ago*, *on Nov 3*, *last Thursday* or *between Nov 1 and Nov 3*; the *Date* chip then names the range. A range like *last 3 hours* moves with the clock. Nothing leaves your Mac.

## Shortcuts and Spotlight
Pesto’s actions are App Shortcuts, so they show up in the Shortcuts app and in Spotlight (type “Search Pesto” or “Open Pesto”). *Search Pesto* opens the shelf with your query already typed; *Copy from Pesto* and *Copy Text to Pesto* work in your own shortcuts.

## The menu bar
The menu bar icon opens the shelf, the floating window and Settings. It also has *Pause Capturing*, *Hide Clip Contents*
(and *Show Clip Contents* afterwards), *Stop Pasting One by One* while it is running, *Clear History* (the last 5 minutes, the
last hour, today, or everything except pinned clips and clips in collections; each asks you to confirm), *Check for Updates…* (replaced by *Restart to Update* while a downloaded update is waiting) and *About Pesto*.

## Keyboard on iPhone and iPad

The iPhone and iPad keyboard comes in three sizes: **Small**, **System** and **Large**. System, the default, matches Apple's native keyboard height (two rows of cards on upright iPhone), so switching keyboards does not shift the app. Small shows one row of cards and Large shows bigger cards. Search keeps the size you chose.
The keyboard can grow to make room for the controls. Its settings keep the size chooser above the preview.

With Full Access on, the keyboard can save what you copy while it is open. In Pesto's settings, open *Keyboard & AutoFill* and turn on *Save automatically* under *Copies made while the keyboard is open*. The keyboard then saves each copy as you make it. iOS asks for permission each time unless you set *Paste from Other Apps* to **Allow** (in the iOS Settings app, under Apps, then Pesto). With it off (the default), what you copy is saved the next time you open Pesto, and *Save Selection* saves text you select.

You can also choose this when you set up the keyboard. Text and links the keyboard saves appear first among its recent clips and stay there when the keyboard closes or you insert them, so you can keep working without opening Pesto; pictures go straight to Pesto's encrypted inbox. Everything reaches your history the next time you open Pesto. Passwords and anything an app marks private are never saved.

Copies from your Mac or other devices that arrive through Apple's Universal Clipboard are kept only with *Keep
copies from other devices* on, in Pesto's settings under *Other Devices*, beside Sync. It is on unless you turn
it off. Clips from synced devices arrive either way. A copy that arrives both through Universal Clipboard and
through sync is one clip.

To save text you selected in an app, use *Save Selection*, the first chip while text is selected. The keyboard's All lists your clips newest first, pinned ones included.

Tapping a text clip inserts it right away (there is no long-press paste). Tapping an animated GIF on the keyboard copies the full animated GIF (`UTType.gif`) without creating another clip (up to 8 recent GIFs, 6 MB each, 24 MB total are kept ready for the keyboard). Tapping another picture copies it at full size, ready to paste, without the place and camera details a photo carries. The keyboard keeps up to 24 pictures ready this way (24 MB in all), pinned ones first, and makes one over 3 MB smaller to fit. For any other picture it copies a small version and says so; for the original, open Pesto and copy it there.
