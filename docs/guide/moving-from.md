[← Pesto user guide](README.md)

# Moving from another app

Bring your clipboard history, pinned clips or snippets into Pesto from other apps.

## Before you switch
- **Shared pinboards from Paste do not carry over.** Share collections as `.pesto` files instead. Sync your own Macs, iPhones and iPads through iCloud Drive (*Settings → Data → Sync with my other devices*, off by default) or keep encrypted per-Mac backups.
- **⇧⌘V may collide with your old app.** Paste also uses ⇧⌘V (Maccy uses ⇧⌘C; some apps use ⇧⌘V for plain-text paste). Quit the old app first or pick another shortcut in *Settings → Shortcuts*.
- **Search reads the first 500 characters** of each clip (plus titles, notes, tags, link titles and picture text), with semantic search in English. There is no regex or fuzzy mode.
- **Excluded-app lists do not transfer.** Pesto excludes password managers by default; add more apps in *Settings → Privacy*.
- **Check retention first.** Pesto keeps 90 days of clips by default on new installs in *Settings → Data*. Imported clips keep their original dates, so clips older than *Keep clips for* are skipped. Raise that limit before importing older history.

## How import works
[Watch an import](https://copypesto.net/features/#import). Nothing comes over until you review the preview sheet.

After setup, if Pesto detects a supported clipboard manager installed on your Mac, the shelf offers a one-time import banner. With multiple apps installed, *Choose…* opens *Settings → Data → Found on this Mac*, where each app has its own *Import…* button (requiring Touch ID or your password when History Lock is on). *Not Now* dismisses the banner; the card remains in *Settings → Data* as long as a supported app is installed. Pesto checks only where apps are installed and opens no data until you import.

Every import copies the source database to a temporary folder, reads it read-only and deletes the copy afterwards. Original apps stay untouched. Duplicates, excluded apps and concealed copies are skipped, secret masking applies as usual, and imported clips are encrypted under your Mac's key.

The preview sheet counts what will come in and why anything stays behind: too old, past *Keep at most*, too large, empty, built-in samples, concealed/excluded copies, or missing full payloads (Pesto never imports a tiny preview in place of a missing file or picture).

Pesto imports at most 20,000 clips at a time, up to 1 GB of them from Paste and 500 MB from any other app. Larger libraries still import: collections come first, then the newest history, and the sheet states the exact split. Progress and a *Stop* button show in *Settings → Data* (already-imported clips remain; clearing history stops a running import). An import of up to 200 clips is one **⌘Z**.

## Supported clipboard managers
Open *Settings → Data → Another app's library → Import…*. For every app below, the file chooser starts in its default folder and you can leave the other app running.

| App | Source file / folder | What comes over | Notes & limits |
|---|---|---|---|
| **Paste** | Paste library (App Store, Setapp or direct; press `⇧⌘.` if hidden) | History, rich text, links, pictures, files (read from Paste's hidden sidecar folder); pinboards become pinned collections (locked stays locked) | Tested on Paste 7 and Paste 4 or earlier (5–6 untested). Multi-board clips join their first collection; dates replace manual order; custom colors become neutral; only first item of multi-item copies; local file only (not iCloud-only data). Re-run on pre-1.7 imports to pull missing media. |
| **Maccy** | `Storage.sqlite` (1.x/2.x) or `CoreData.sqlite` | Plain/rich text, HTML, links, pictures (with external blobs), source apps, copy times; pinned → "Pinned in Maccy" | Skips duplicates, concealed/transient copies and empty items. |
| **Alfred** | `clipboard.alfdb` (+ `clipboard.alfdb.data`) | Text, file paths (multi-file too), pictures, source apps, copy times | Skips concealed copies. Import snippets separately via JSON. |
| **CleanClip** | `Storage.sqlite` | Full text, links, files, pictures, aliases, collections, source apps, copy times; loose pins → "Pinned in CleanClip" | Skips CleanClip's built-in tutorial clips. |
| **PasteNow** | `PasteNow.sqlite` | Plain/rich text, links, files, pictures, titles, lists as collections, source apps, copy times | — |
| **CopyClip / 2** | `copyclip.sqlite` | Text, copy times, source apps (CopyClip 2); pinned → "Pinned in CopyClip" | — |
| **PastePal** | `PastePal2.sqlite` | Text, rich text, links, files, pictures, titles, collections, source apps, copy times; loose pins → "Pinned in PastePal" | Skips clips deleted in PastePal. |
| **Pastebot 3** | `Documents` folder | History and pasteboards as collections, text, rich text, pictures, files, titles, source apps, copy times | Skips default starter boards ("Terminal", "Creative Quotes", "GIFs") and filters. |
| **Clipy** | `sqlite.db` | Text, links, pictures, enabled snippets by folder, copy times | Clipy 1.2.1 or earlier (`default.realm`) cannot be read; update and open Clipy once first. |
| **Flycut** | `com.generalarcade.flycut.plist` | Plain text, source apps, copy times; favorites → "Favorites in Flycut" | — |
| **Unclutter** | `history.plist` and `favorites.plist` | Text, links, files, pictures, source apps, copy times; favorites → "Favorites in Unclutter" | Skips Unclutter's two default sample favorites. |

## Other files (CSV, JSON or text)
Choose *Settings → Data → Another app's library → Import… → Other File…* to import CSV, JSON or plain-text exports. After optional History Lock authentication, map the text, date and pinned columns (unread columns stay untouched) or choose how plain text splits clips (blank lines, single lines or dash dividers). Rows without dates keep file order and receive today's date. Pictures and files are not imported; secrets are masked and duplicates skipped.

## Snippets from Raycast, TextExpander or Alfred
Choose *Settings → Data → Another app's library → Import… → Snippets File…* and pick a Raycast JSON export (Pesto does not read `.alfredsnippets` or TextExpander native files directly, and expands snippets on paste rather than by typed abbreviation). Single-brace tokens (`{date}`, `{time}`, `{datetime}`, `{cursor}`, `{clipboard}`, `{selection}`, `{uuid}`) convert to Pesto's `{{…}}` syntax. Raycast `{argument}` and TextExpander `%filltext`, `%fillarea`, `%fillpopup` and `%fillpart` become interactive fill-in questions. Snippets without placeholders import as pinned clips; unsupported placeholders (such as `{date format="yyyy"}`) stay literal.

## Raycast clipboard history
Raycast encrypts its clipboard database with SQLCipher in your login Keychain, so Pesto cannot read its history directly. Export and import Raycast snippets via JSON as above.

## Custom JSON import
If *Other File…* does not fit, build a JSON array matching Pesto's *Export History* format (text, code, URL or color only; first 500 characters per clip; ISO 8601 timestamps; fresh UUIDs):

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

Need full-fidelity import for another app? Request an importer (see `SUPPORT.md`) with a small sample file.

---

[← Getting started](getting-started.md) · [User guide](README.md) · [Using Pesto →](using-pesto.md)
