[← Pesto user guide](README.md)

# Pesto settings, pane by pane

Open Settings from the menu bar icon (or **⌘,** on the shelf). Seven panes group settings by topic, and a sidebar search field jumps directly to any control and highlights it. Controls always show their current state, notes follow controls, and destructive actions sit last.

## General
![The General pane of Pesto's settings: launch at login, the menu bar icon, how the shelf opens and update checks.](../images/settings-general-light.png)

The header displays the version and opens **About Pesto**.

- **Review Your Setup:** reopens the onboarding switches (login item, updates, History Lock, link previews, Universal Clipboard, screen sharing, retention, backup and sync). *Worth a look* surfaces up to three relevant items based solely on local counts (never clip contents), plus any missing permission.
- **Startup & updates:** *Launch Pesto at login* (reports macOS approval errors inline), *Show Pesto in the menu bar* (with it hidden, **⇧⌘V** still opens the shelf and launching Pesto from Applications opens Settings), *Check for updates automatically* (checks `copypesto.net` with version + IP only), *Install updates automatically* (installs on quit when on; asks first when off) and **Check Now**. Waiting updates add **Restart Now** and **What's New**.
- **Shelf:** *Open a small menu at the cursor* (off by default) shows a mouse-only 5-clip menu at the caret in text fields; off always opens the keyboard-driven shelf.
- **Show suggestions on the shelf** (on by default): offers paste shortcuts for clips pasted on three or more days, snippets for near-duplicate clips, cleanup for unused shortcuts, and one-time workflow tips (spaced a week apart; second *No Thanks* is permanent; *Reset Suggestions* clears declines). Uses only local paste-day counts and similarity fingerprints.
- **Copy and paste:** *Play sounds on copy and paste* (off by default), *Save pictures to* folder, and *Double-press ⌘C to append to the last clip* (off by default; requires Accessibility).
- **Floating window:** *Paste from the floating window* switches click/Return between pasting and copying only.
- **Apple Intelligence** (on by default): single switch for Summarize/Translate/Extract, Describe Image, picture screening and Ask Pesto. Displays readiness on this Mac; off grays out AI actions. Nothing leaves your Mac.
- **Widgets:** enables the Recent Clips desktop widget on widget-signed Mac builds (tiles open `pesto://clip/<id>`; locked while History Lock is active).
- **Permissions & Support:** Accessibility status with *Open Settings…* shortcuts, plus links to GitHub issue/feature/security forms or a blank support email (never attaches clips or logs).

## Appearance
![The Appearance pane: the theme, Match App Icon, card size, shelf and accent color choices.](../images/settings-appearance-light.png)

A live shelf preview at the top updates with every setting below.

- **Shelf surface:** *Solid* (default, theme-tinted opaque ground) or *Glass* (translucent desktop backdrop; falls back to Solid when *Reduce Transparency* is enabled).
- **Shelf position:** *Bottom* (default, above the Dock) or *Top* (below the menu bar / notch; hover preview flips accordingly).

![The shelf on Glass: the cards sit on a see-through shelf that shows a little of the desktop.](../images/shelf-glass.png)

- **Theme & Match App Icon:** choose **Basil** (default), **Parmesan** (warm cream and gold), **Pine nut** (sand and amber) or **Mortar** (cool stone and sage). Each theme sets shelf tint, contrast-checked colors, accent and (while *Match App Icon* is on by default) the Dock/switcher jar icon while a Pesto window is open (Finder and Launchpad always keep the signed Basil bundle icon). *Use another theme in dark mode* picks an independent dark theme.

![The shelf in the Parmesan theme: a warm cream wash and a gold accent.](../images/theme-parmesan-light.png)
![The shelf in the Mortar theme: cool stone and a sage accent.](../images/theme-mortar-light.png)

- **Cards, Light/Dark & Accent:** card width slider from 160 to 240 pt with Small/Medium/Large snap ticks (scales card text proportionally), appearance mode (Light, Dark, System), and accent swatches (theme default, Blue, Purple, Pink, Red, Orange, Graphite or custom *Other*).

## Privacy
![The Privacy pane: the history lock, apps Pesto ignores, and what is blurred or kept hidden.](../images/settings-privacy-light.png)

- **Encrypted on this Mac:** summarizes local Keychain encryption, zero uploads, on-device AI, update checks and backup state.
- **History lock:** Touch ID or password lock, plus *Ask for Touch ID again after* (1, 5, 15 minutes or 1 hour). That window governs re-locking, revealing hidden clips, and backups/exports while locked. *Clear Everything*, showing recovery keys and disabling the lock always prompt immediately.
- **App exclusions:** built-in password managers (append-only; installed ones are shown) plus any apps you add. *Allow…* temporarily captures from a password manager for 15 minutes, 1 hour, 4 hours or until Pesto quits (after authentication): copies stay hidden as *Credential* and expire when the allowance ends (or after 24 hours / next launch; pin to keep).
- **Learned from your choices:** lists local rules taught by *Treat as Secret*, heuristic *Not a Secret*, *Mark as Sensitive* on links, and *Always Cover Clips from* an app. Text rules display as "A copied text" (click *Show* after authentication to inspect up to 500 characters from live history). *Add Rule…* adds a site (immediately covering matching history items) or app manually. Supports *Forget*, *Forget All…* and turning off *Learn from my choices*.
- **Other devices (Universal Clipboard):** *Keep copies from other devices* (on for new installs; off for upgraded Macs until enabled) records clips from your other Apple devices with a phone icon and *Other Devices* filter chip. Universal Clipboard photos/files are skipped because macOS restricts background access (counted under *Left out of your history*).
- **Left out of your history:** local counters (never clip content) of skipped excluded, concealed and remote copies, with a reset button.
- **Explicit pictures and links (Sensitive content):** choose **Show**, **Blur** (default), **Hide** or **Strict**. *Strict* hides previously flagged items and skips new flagged links plus pictures/GIFs that fail or cannot complete on-device screening (replaces legacy *Skip Sensitive Media*). Available on iPhone and iPad too.

[See the Mac content filter with Strict selected.](../images/settings-strict-content.png)

- **Screen sharing, Drag metadata & Link previews:** *Hide contents during screen sharing* detects mirrored displays, common sharing/recording apps and browser sharing bars in Chrome, Firefox, Edge, Brave and Arc (for Safari or single-tab shares, use *Hide Clip Contents* manually or via Shortcuts/Focus; browser-share covers stay on until the browser quits or you click *Show Clip Contents*). *Strip photo metadata when dragging out* (off by default, available on Mac, iPhone and iPad) removes GPS, camera, date and author metadata when dragging a photo into another app. *Load link previews* (on for new installs) toggles page title/image and browser GIF fetches.

## Shortcuts
![The Shortcuts pane: a recorder for each global shortcut, with the keys of the shelf listed below.](../images/settings-shortcuts.png)

- **Everywhere:** click any row to record a shortcut requiring **⌘**, **⌥** or **⌃** (Esc cancels). Pesto blocks system/duplicate conflicts and flags shortcuts held by other apps. Row menus offer *Change…*, *Reset to Default* and *Turn Off*. Defaults: *Open the shelf* (**⇧⌘V**), *Paste as plain text* (**⌃⌥⌘V**); *Paste the previous clip* (was ⌥⌘V before; existing installs keep it), *Show or hide the floating window*, *Pause or resume capturing* and *Hide or show clip contents* start unset.
- **Pinned clip shortcuts:** lists clips bound to **⌃1**–**⌃9** with a *Remove* button (assigning from a clip's menu pins it; unpinning frees the key).
- **On the shelf:** read-only reference of fixed shelf keys.

## Collections
![The Collections pane: the list of collections, with a button to create one.](../images/settings-collections.png)

Create (*Add Collection*), edit, drag-reorder, delete, and import/export (`.pesto` or legacy `.json`, pictures included, secrets and file clips excluded) manual and smart collections. Smart collections never move clips out of manual collections. Pesto surfaces smart suggestions automatically under **From your clips** (kinds, frequent apps, other devices with live counts), **Topics** (on-device clusters) and **Starters** (on new histories); click *Add* to create or **×** to dismiss permanently.

## Snippets
![The Snippets pane: your saved snippets with their placeholders, and a button to add one.](../images/settings-snippets.png)

Sections appear in order: **Your snippets** (double-click or click *Edit* to open in the Clip window; *Add Snippet* creates one with at least one placeholder), **Starters**, **From your clips** (clips pasted more than twice), **Placeholders you can use** (with *See the guide*), and settings below.

| Placeholder | What it pastes | Example |
|---|---|---|
| `{{date}}` | Today's date, in your Mac's short format | 5/15/2026 |
| `{{date:dmy}}` | Today in day/month/year order | 15/05/2026 |
| `{{date:mdy}}` | Today in month/day/year order | 05/15/2026 |
| `{{time}}` | The current time, in your Mac's short format | 2:30 PM |
| `{{datetime}}` | The date and the time, with a space between | 5/15/2026 2:30 PM |
| `{{isodate}}` | Today's date as year-month-day, whatever your region | 2026-05-15 |
| `{{weekday}}` | The day of the week | Friday |
| `{{date+Nd}}` | The date N days from now: `{{date+3d}}` | 5/18/2026 |
| `{{date-Nd}}` | The date N days ago: `{{date-1d}}` | 5/14/2026 |
| `{{clipboard}}` | The text on the clipboard when you paste | whatever you copied last |
| `{{selection}}` | Selected text in the active app | selected text |
| `{{uuid}}` | A new random ID each time | 3f2b8c1e-9a47-4d0e-b6a5-1c2d3e4f5a6b |
| `{{app}}` | The name of the app you paste into | Mail |
| `{{cursor}}` | Nothing: after a plain-text paste, the caret lands here | |

Unknown tokens (such as `{{name}}`) paste literally, and non-snippet clips never expand braces. Interactive fill-ins (`Add Question…`, `Suggest Names`) are documented in [Snippets](using-pesto.md#snippets).

![The Snippets pane scrolled down: the Placeholders you can use section lists each token with its meaning, above the Remember fill-in values setting.](../images/settings-snippet-placeholders.png)

- **Remember fill-in values** (on by default): pre-fills your last non-secret answers, encrypted with the snippet; turning it off erases stored values.
- **Suggestion statistics:** local counts of shown/accepted/declined suggestions with *Copy Summary* (never sent automatically).

## Data
![The Data pane: where your clips are, backup, import from another app, export, and Clear Everything.](../images/settings-data.png)

Shows live clip count, disk size and oldest clip date above **History**, **Backup** and **Sync**.

- **History:** retention period (1 day to forever; default 90 days on new Mac, iPhone and iPad installs, or 30 days if setup is skipped), maximum clip count (default 5,000; pinned clips exempt), *Clear history when the screen locks* and *Clear history on quit*.
- **Backup (*Back up this Mac*, off by default, per Mac):** writes one encrypted `.pestobackup` file (retaining one previous copy beside it) to iCloud Drive or any folder you choose, protected by a passphrase or recovery key only. Includes clips, pins, collections, snippets and non-security settings (excludes History Lock, screen-share blur, excluded apps, temporary allowances and clips over 10 MB; secrets optional via *Include clips with secrets*). Automatic mode updates a few minutes after changes (at most hourly); manual mode writes on *Back Up Now*. Status flags missing folders, shrink anomalies or Keychain pauses (*Resume Backup…*). *Show Recovery Key…* requires authentication. *Restore from Backup…* (or opening a `.pestobackup` file) previews additions without duplicating or reordering history and asks before applying stricter retention settings.
- **Sync with my other devices (off by default, per device):** syncs clips, pins, collections and snippets across Macs, iPhones and iPads via encrypted files in iCloud Drive or a chosen folder. **Sync is not a backup:** deletes and *Clear History* propagate to all synced devices (clear-on-lock/quit and *Clear Everything* stay local). Offline text edits create a conflict copy; offline notes merge. Optional *Also sync clips with secrets* sends secrets hidden; clips over 10 MB, temporary allowances, settings, shortcuts and exclusions never sync. Shows live status (*Up to date*, *Receiving*, *Paused*, *Folder Missing*, *New key needed*, *Refused*), folder controls, *Show Recovery Key…*, *Show Pairing Code…* (5-minute single-use QR scanned in iOS Pesto), eight-word approval, read-only *Devices in This Sync*, *Turn Off Sync*, *Leave Sync…* (removes this Mac's sync files only) and *Reset Sync…* (rotates key for all devices). *What goes where* compares Backup vs Sync side by side.
- **Clean up copied text:** switches applied on capture for stripping tracking parameters (`utm_`, ad-click IDs), normalizing line endings, trimming whitespace and collapsing duplicate spaces.
- **Found on this Mac & Import/Export:** one-click importers for detected apps plus *Another app's library → Import…* (11 apps, *Other File…* CSV/JSON/text, and Raycast *Snippets File…*; see [Moving from another app](moving-from.md)), and plain JSON text export/import (first 500 characters, omitting secrets, pictures, files and locked collections; authenticates when History Lock is on).
- **Maintenance, Activity & Start over:** rebuild the semantic search index, inspect 7- or 30-day local copy stats, or run **Clear Everything…** (authenticated wipe of all clips, pins, collections and snippets while keeping preferences; lets you keep/pause or delete your backup).

## About Pesto
![The About window: Pesto's version, links and copy of the diagnostics.](../images/about.png)

Shows version/build, links to website, release notes, privacy page and the iOS App Store listing, plus *Check for Updates…*, *Show Welcome Screen* and *Copy Diagnostics*. Press **Esc** to close Settings when no field, sheet or recorder is active.

---

[← Keyboard shortcuts](shortcuts.md) · [User guide](README.md) · [Automation →](automation.md)
