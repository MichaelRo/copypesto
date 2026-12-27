# Moving from another app

Bring your clipboard history, pinned clips or snippets into Pesto from other apps.

## Before you switch
- **Paste's shared pinboards do not carry over.** Share a collection as a `.pesto` file instead. Pesto keeps your own
  devices in step through iCloud Drive, Macs and the Pesto app on iPhone and iPad alike (*Settings → Data → Sync with my
  other devices*, off until you turn it on). You can also keep one encrypted backup file per Mac and restore it by hand.
- **⇧⌘V may collide with your old app.** Paste also uses it. Quit the old app first, or record another shortcut in
  *Settings → Shortcuts*; the second app to start loses the key. Maccy's default is ⇧⌘C. Some apps use ⇧⌘V for "paste
  without formatting".
- **Search reads the first 500 characters of each clip**, with words, meaning and the text inside pictures. There is no
  regular-expression or fuzzy mode.
- **Your old app's ignored-apps list does not come across.** Pesto has its own exclusions (*Settings → Privacy*), and
  password managers are skipped by default.
- **Pesto keeps 90 days of clips by default on Mac (30 days on iPhone and iPad)** (*Settings → Data*). Imported history keeps its original dates, so clips older than
  *Keep clips for* are not imported: Pesto would remove them at the next cleanup. Raise that setting first to bring in more.

## How Pesto finds and imports your history
[Watch an import](https://copypesto.net/features/#import). You see what the other app holds before anything comes over.

If another supported clipboard manager is installed when you finish setup, the shelf shows a one-time line offering to bring its history
over. With one app, *Import…* opens *Settings → Data* at that app's import. With several ("You have Paste and Maccy"), *Choose…* opens
*Settings → Data* at **Found on this Mac**, a card with a row for each app and its own *Import…* button; you import them one at a
time, and each asks for a file of its own (and Touch ID or your password when History Lock is on), so nothing is merged blind. *Not Now* ends the offer for every app. Pesto
finds the apps by asking macOS where they are installed; it opens none of their data until you choose to import. The card stays in
*Settings → Data* whenever one is installed, and a row says how many clips it brought in until you quit Pesto.

Every import copies the database to a temporary folder that Pesto removes afterwards, opens the copy read-only and leaves the original app untouched. Clips you already have are skipped, Pesto's exclusion and secret-masking rules apply as on a live copy, and every imported clip is encrypted on disk under your Mac's key.

Before anything is saved, a sheet shows how many clips will come in and how many stay behind, with the reason for each: older than *Keep clips for*, past *Keep at most*, too large, empty, sample clips that came with the app, copies marked private (as password managers mark theirs) or made in an excluded app, or clips whose picture, file or full text the app no longer has. Pesto leaves such a clip out and does not import a small preview in its place.

Pesto imports at most 20,000 clips at a time, up to 1 GB of them from Paste and 500 MB from any other app. A bigger library is not refused: your collections come first, then the newest history, and the sheet says how many of the clips will come in ("4,200 of 30,000 clips will be imported: your collections and the newest 3,200").

While an import runs, *Settings → Data* shows how far it is, with a *Stop* button. What came in before you stop stays in Pesto. Clearing the history stops a running import first. An import of up to 200 clips is one **⌘Z**.

## Moving from Paste
*Settings → Data → Another app's library → Import… → From Paste…* reads a copy of your Paste library and leaves Paste unchanged. It is tested with
Paste 7 and with the library formats of Paste 4 and earlier; Paste 5 and 6 are not tested. Each of its pinboards becomes a collection, and those clips are
pinned. A pinboard you locked in Paste becomes a collection locked in Pesto. The clipboard history comes along unless you turn it off in the sheet; those
clips are not pinned, so your retention setting removes them as they get old. Formatting (bold, links, rich text) comes across with a clip, as it does when
you copy one. What does not:
- A clip that sat in two pinboards ends up in one collection (the first it meets).
- Manual order inside a pinboard: clips are ordered by date, and a pinboard's color is replaced by a neutral one unless it
  is one of Paste's default boards.
- Copies Paste marked concealed or transient (a password manager's, for example) are skipped, as a live copy would be.
- Only the first item of a multi-item copy, and nothing that lives only in Paste's iCloud data: Pesto reads the library
  file on this Mac. The file chooser starts where Paste keeps it (the App Store, Setapp and direct versions are all
  looked for); it is a hidden folder, so press ⇧⌘. in the chooser if you have to look for it yourself.
Pictures and files are included: Paste keeps the large ones in a hidden folder beside its library, and Pesto reads them from there, read-only. Versions of Pesto before 1.7 did not, so a library imported with one has its pictures and files missing. Run *Import… → From Paste…* again: clips you already have are skipped, and only what is new comes in.

## Moving from Maccy or Alfred

*Settings → Data → Another app's library → Import…* has dedicated importers for Maccy and Alfred, and detects both automatically if installed.

### Maccy
*Settings → Data → Another app's library → Import… → From Maccy…* opens Maccy's library file (`Storage.sqlite` in Maccy 1.x and 2.x, or `CoreData.sqlite` in older builds, in `~/Library/Containers/org.p0deje.Maccy/Data/Library/Application Support/Maccy/` or `~/Library/Application Support/Maccy/`). The file chooser starts in Maccy's folder, and Maccy can stay running while you import.
- **What comes over:** All stored pasteboard types (plain text, rich text, HTML, links and pictures — including large pictures stored beside the database), source apps and original copy times.
- **Pinned clips:** Pinned clips go to a collection called "Pinned in Maccy".
- **What is skipped:** Clips you already have, copies marked concealed or transient, and clips with no readable content.

### Alfred
*Settings → Data → Another app's library → Import… → From Alfred…* opens Alfred's clipboard database (`clipboard.alfdb` in `~/Library/Application Support/Alfred/Databases/`). The file chooser starts in Alfred's database folder, and Alfred can stay running while you import.
- **What comes over:** Text clips, copied file paths (including multi-file lists), and pictures stored in Alfred's `clipboard.alfdb.data` folder beside the database, with their source apps and original copy times.
- **What is skipped:** Clips you already have and concealed copies.
- **Snippets:** Alfred snippets use separate `.alfredsnippets` files; see *Moving snippets from another app* below to import snippets from a JSON file.

## Moving from other clipboard apps
*Settings → Data → Another app's library → Import…* also includes dedicated importers for eight other macOS clipboard managers. For each app, the file chooser starts in its default folder, Pesto reads a copy read-only and leaves the original untouched, and the preview sheet shows what was found before you confirm.

### CleanClip
Reads CleanClip's database (`Storage.sqlite` in `~/Library/Application Support/CleanClip/`). Brings in text, links, files and pictures in full, custom aliases, collections, source apps and copy times. Pinned clips without a list go to "Pinned in CleanClip". The clips of CleanClip's own tutorial stay out.

### PasteNow
Reads PasteNow's database (`PasteNow.sqlite`). Brings in plain text, rich text, links, files, pictures, titles, source apps and copy times. Each list becomes its own collection.

### CopyClip
Reads the database of CopyClip or CopyClip 2 (`copyclip.sqlite`). Brings in the text of each clip with its copy time and, from CopyClip 2, its source app. Pinned clips go to "Pinned in CopyClip".

### PastePal
Reads PastePal's database (`PastePal2.sqlite`). Brings in text, rich text, links, files, pictures, custom names, collections, source apps and copy times. Clips you deleted in PastePal stay out. Pinned clips without a collection go to "Pinned in PastePal".

### Pastebot
Reads Pastebot 3: choose the `Documents` folder the file chooser opens. Brings in the clipboard history and your pasteboards, each as a collection, with text, rich text, pictures, files, custom titles, source apps and copy times. The pasteboards a new Pastebot starts with ("Terminal", "Creative Quotes" and "GIFs") stay out, and so do its filters.

### Clipy
Reads Clipy's database (`sqlite.db` in `~/Library/Application Support/com.clipy-app.Clipy/`). Brings in text, links, pictures, enabled snippets organized by folder, and copy times. Clipy 1.2.1 and earlier kept a different file (`default.realm`), which Pesto cannot read: update Clipy, open it once, then import.

### Flycut
Reads Flycut's preferences store (`com.generalarcade.flycut.plist`). Brings in plain-text clips, source apps and copy times. Favorites go to a collection called "Favorites in Flycut".

### Unclutter
Reads Unclutter's clipboard folder (`history.plist` and `favorites.plist`). Brings in text, links, files and pictures with their source apps and copy times. Favorites go to a collection called "Favorites in Unclutter". The two sample favorites of a new Unclutter stay out.

## Moving from an app that is not listed
*Settings → Data → Another app's library → Import… → Other File…* reads a CSV, JSON or text file of clips, which most clipboard
managers can export. Pesto asks for the file (after Touch ID or your password when History Lock is on), then shows what it found: for a CSV or a JSON list, which
column is the clip's text, when it was copied and whether it is pinned (it picks them by name when it can; a column you
do not choose is never read); for a text file, whether one clip is a block between blank lines, a line, or a block between
lines of dashes. *Continue* shows the usual import preview with its counts, and nothing comes in until you press *Import*.
Rows with no date keep the file's order and are dated now; pictures and files are not imported, secrets are masked as on a copy,
and clips you already have are skipped.

## Moving snippets from another app
*Settings → Data → Another app's library → Import… → Snippets File…* reads the JSON file Raycast exports (Pesto does not
read Alfred's own `.alfredsnippets` file or TextExpander's directly, and has no abbreviation expansion: a snippet is a pinned
clip you paste from the shelf). Single-brace placeholders such as `{date}`, `{clipboard}`, `{selection}` and `{uuid}` become Pesto's `{{date}}`, `{{clipboard}}`, `{{selection}}` and `{{uuid}}`. Raycast `{argument}` placeholders and TextExpander `%filltext`, `%fillarea`, `%fillpopup` and `%fillpart` fill-ins become snippets that ask when you paste.
A snippet with no placeholder is pinned as an ordinary clip, and one that uses something Pesto does not fill in, such as
`{date format="yyyy"}`, keeps that text as typed; the sheet counts both.

## Raycast
Raycast encrypts its local clipboard database with SQLCipher using a key stored in your login Keychain, so Pesto cannot read its clipboard history directly. You can import Raycast snippets via JSON export: see *Moving snippets from another app* above.

## Moving anything else
Try *Other File…* first (see above). If your app's export does not fit, Pesto also reads the JSON that its own *Export History* writes, so a script can build one. The file is a JSON array of clips:

```json
[
  {
    "id": "6A8C5B0E-2B2F-4D43-9E8C-5C1D3A0F7E11",
    "timestamp": "2026-10-16T09:30:00Z",
    "type": "text",
    "previewText": "the clip's text",
    "sourceApp": "Safari",
    "sourceBundleID": "com.apple.Safari",
    "customTitle": null,
    "userNote": null,
    "tags": [],
    "isPinned": false
  }
]
```
`type` is `text`, `code`, `url` or `color`; only text can be imported this way, and only its first 500 characters.
Dates are ISO 8601 and `id` is a new UUID for each clip. To bring in a library with pictures or full text, ask for an
importer for that app (`SUPPORT.md` says where) and attach a small sample file.
