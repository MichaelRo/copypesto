[← Pesto user guide](README.md)

# Pesto on iPhone and iPad

Pesto for iPhone and iPad (iOS 18 or iPadOS 18 and later) keeps an encrypted clipboard history on your device and optionally syncs with your Mac and other devices through a folder you choose. Every feature is free, with no account or subscription.

Because iOS does not allow background clipboard watching, you add clips via Paste, the Share sheet, Shortcuts or the Pesto keyboard, and insert them in other apps via AutoFill, the Pesto keyboard or widgets.

## Your library
Your clips appear as cards in a responsive grid. On iPad, wider windows taller than 500 pt show a collection sidebar beside the grid; smaller freeform windows switch automatically to the chip row. Drag and drop and hardware keyboard shortcuts work throughout.

![The Pesto library on iPad: collections in the sidebar, clips as cards beside it.](../images/ipad-light.png)

- **Tap to open or to copy:** *When you tap a clip*, under *History & Capture* in Settings, is **Open** or **Copy**. It starts on Open, also when you update from 1.14 or earlier, where a tap always copied. The setting is per device.
  - **Open:** a tap shows the clip in **Details**, and each card except a file's gets a **Copy** button at its foot. Hidden clips open still hidden.
  - **Copy:** a tap copies the clip.
- **Copying:** secrets copy as device-only (`localOnly`) and clear from the clipboard after two minutes. Returning to *All* within two minutes keeps your scroll position; tap the active *All* chip or pull to refresh to jump back to the newest clip.
- **Search and Ask Pesto:** searches the first 500 characters of each clip, titles, notes, tags, link titles, visible card labels and picture OCR. Filter chips narrow by kind, time, source app or *Other Devices*. Tap an active filter to clear it, or tap its arrow to pick another date or app. Tap **Ask** to turn plain-English questions into filters via Apple Intelligence or local rules.
- **Card menu:** touch and hold a card for **Copy**, **Share** (or **Show**), **Pin** and **Delete**, followed by **Open With**, **Copy As** (and **Copy Recognized Text** directly at the top level on pictures with OCR), **Add to Collection**, **Color**, **Edit** (on text, code, link and color clips) or **Details** (on pictures, files and covered clips), **Select Clips** and **Privacy** (which holds **Mark as Sensitive**, **Always Cover Clips from …**, **Treat as Secret** / **Not a Secret** and **Set Expiry**).
- **Details and full-screen pictures:** tap the picture inside **Details** for an edge-to-edge viewer with pinch-to-zoom (1×–5×), double-tap zoom, pan, tap-to-hide controls and a toolbar **Copy Recognized Text** button when OCR is available. GIFs play when you touch and hold the card, in Details and full screen (showing the first frame when Reduce Motion is on). Tap **Edit** (or **Details** on pictures, files and covered clips) to change title, text (tap inline to edit with auto-save and Undo banner, or **Edit Text** for very long text), collection, color, tags (`+ Tag` / tap to remove), note, expiry and privacy chips, or view the synced device name.
- **Snippets:** snippet cards tint placeholders inline, list fill-ins under **When you copy**, and offer **Insert** for questions and automatic fills. Select changing words in any text clip and choose **Make Question** (or **Make Snippet…**) to convert it in place; touch and hold **+** for **New Note** (saves in *All* even from *Snippets*) or **New Snippet**. Removing the last question keeps the clip pinned with an Undo notice.
- **Multi-select:** select multiple clips to batch copy, pin, color, file or delete. Each selected card shows its number, and clips copy and drag out in that order. When active filters hide selected clips, the bar shows the off-screen count (*3 selected, 1 not shown*). When a selection mixes photos or files with text, *Copy All* stays visible dimmed and tapping it notes *"Copy All joins text clips only."* so nothing is silently dropped; text-only selections join in the order you picked them, single-line items with `\n` and multi-line items with `\n\n`.
- **Collections and reordering:** pinned clips and clips in collections survive retention and *Clear History*. Drag a clip onto a collection chip, the iPad sidebar or **+** to file it (hold near the chip-row edge to scroll). Inside an unlocked manual collection, drag clips to reorder them (or use VoiceOver **Move Earlier** / **Move Later**, with Undo). On iPad, drag eligible clips into other apps (clips in locked collections stay inside Pesto). Tap an active collection or *Pinned* chip again to return to *All*. On iPhone, touch and hold a chip for **Hide Collection** (restore under *Hidden Collections* in Settings) or to read long names (**Show Full Name** at accessibility sizes).

## Adding clips
- **Paste button & launch capture:** tap the Paste icon in the toolbar to save the clipboard. Turn on *Add copies when Pesto opens* under *History & Capture* in Settings (shows status: *Working*, *Last read was blocked* or *Not tested yet*) and set *Settings app → Apps → Pesto → Paste from Other Apps* to **Allow** (*Open iOS Paste Settings*) to skip paste prompts. Pesto offers this once after you paste manually on several days.
- **Share sheet:** share text, links, pictures, PDFs (up to 10 MB, sealed), `.pesto` collection files (opens the importer directly) and videos or files (lightweight file cards with video poster thumbnails) from any app. Pick any unlocked manual collection right in the Share sheet or keep *All History*.
- **Shortcuts, Action Button, Back Tap & Control Center:** trigger **Add Clipboard to Pesto** hands-free ([Automation](automation.md)).
- **Drag and drop:** drag text, links or pictures onto the grid from another app.
- **Mac file clips:** show their filename and metadata on iPhone/iPad; open the actual file on your Mac.
- **Universal Clipboard:** copies from your Mac or other Apple devices arrive automatically while *Keep copies from other devices* is on (under *Other Devices* on iPhone or *Sync & Devices* on iPad, on by default). Duplicates arriving via both Universal Clipboard and sync merge into one clip.

## Putting clips back in other apps

![Pesto on iPhone: the library, the Pesto keyboard putting an address into a message, and the widget on the Home Screen.](../images/iphone-light.png)

### AutoFill
AutoFill inserts text clips, links and snippets directly into any text field without leaving your app. Apple groups all text-insertion providers under *AutoFill & Passwords*; Pesto never stores, reads or fills passwords, passkeys or one-time codes.

1. Open *Keyboard & AutoFill* in Pesto's settings and enable AutoFill.
2. In any text field, tap or touch and hold → **AutoFill → Passwords → Pesto** and choose a clip. Interactive snippets prompt for their answers right inside AutoFill (iOS places the cursor afterwards).

AutoFill's chip bar includes a **Filter** menu (**Kind**, **When**, **From App** and **From Other Devices**, showing only categories with entries) with active filters shown as removable chips. Typing a question while Apple Intelligence is enabled also surfaces an **Ask Pesto** banner button above the grid. Pesto suggests AutoFill once after your first pin/snippet or frequent copy-and-switch use.

### The Pesto keyboard
Add the keyboard in the iOS Settings app (*General → Keyboard → Keyboards → Add New Keyboard*). Without Full Access it types numbers and punctuation; with Full Access it shows your recent clips (newest first, including pins), snippets and chosen collections.

- **Sizes:** choose **Small** (one row), **System** (default; matches native iOS keyboard height with two rows on upright iPhone so switching never shifts layouts) or **Large** in *Keyboard & AutoFill*. Search preserves your chosen size.
- **Inserting clips:** tap text clips to insert immediately; snippet fill-ins step through answers with **Back**, **Next** and **Insert** (and honor `{{cursor}}`). iOS lets a keyboard insert only text, so pictures and GIFs have a small copy mark: tap one to copy it, then paste it. Tapping an animated GIF copies the full `UTType.gif` without creating a duplicate clip (up to 8 recent GIFs, 6 MB each, 24 MB total). Tapping a photo copies it full size with location/camera EXIF stripped (up to 24 photos, 24 MB total, pinned first, downscaled over 3 MB; older photos copy a smaller preview with a note).
- **Search and Ask:** keyboard search types strictly into Pesto's own search field, never into the host app. Type `@` or `from:` for inline autocomplete pills, tap **Ask** to convert a question into filters (only your typed query goes to Apple's on-device model, never clip contents), and tap the magnifying-glass return key to browse filtered cards with an active search chip.
- **Saving from the keyboard:** tap *Save Selection* (first chip when text is selected) to save selected text. Turn on *Save automatically* under *Keyboard & AutoFill* (and set *Paste from Other Apps* to **Allow**) to capture copies made while the keyboard is open. Saved text and links appear immediately at the front of the keyboard and move into your library when Pesto opens; pictures go straight to Pesto's encrypted inbox. Concealed/password copies are never saved.

## Widgets
Add the **Recent Clips** widget to your Home Screen or Lock Screen and edit it for Recent, Pinned or a specific collection. While *Clips in widgets* is on and history is unlocked, newly placed widgets populate immediately. Tapping a short text, code, link or color tile (up to 4 KB) copies it in place without opening the app; tapping a longer clip, picture or file opens `pesto://clip/<id>` so Pesto copies or reveals it safely. Lock Screen widgets respect iOS *Face ID & Passcode → Allow Access When Locked*. Secrets, explicit clips and expiring clips never appear. Toggle *Clips in widgets* under *Extensions* (iPhone) or *Privacy* (iPad).

## Pesto's settings & iPad shortcuts
Tap *Settings* in the library: iPad groups settings into eight sidebar pages (*Appearance*, *History & Capture*, *Privacy*, *Sync & Devices*, *Keyboard & AutoFill*, *Snippets*, *Data* and *Support*), while iPhone shows a single list (*Appearance*, *History & Capture*, *Privacy*, *Other Devices*, *Apple Intelligence*, *Extensions*, *Hidden Collections* when any collection is hidden, *Data* and *Support*). Hold **⌘** on a hardware keyboard on iPad for shortcuts:

| Shortcut | What it does |
|---|---|
| **⌘1**–**⌘9** | Copy the first nine clips |
| **Return** | Copy focused clip (or toggle selection while selecting) |
| **Space** | Open Edit or Details for the focused clip |
| **⌘I** | Toggle Edit or Details open or closed |
| **Esc** | Exit search |
| **⌘N** / **⌘F** / **⌘,** | New note / focus search / open Settings |
| **⇧⌘C** / **⇧⌘P** / **⌘⌫** | Copy focused or selected clips / pin or unpin / delete |

## Sync and backup
- **Sync:** enable *Sync* in Settings and pick a shared folder (such as iCloud Drive). Devices exchange encrypted, signed files with no server or account. Offline text edit conflicts create a conflict copy so nothing is lost. Deletes and *Clear History* sync across devices, so sync is not a backup.
- **Pairing a device:** tap *Scan Pairing Code…* and scan the one-time code shown on your Mac or another device (*Show Pairing Code…*; valid five minutes, carries no key, hides during screen recording until tapped; Camera app cannot read it), then confirm *Allow*. Without a camera, use *Compare Words with Another Device…* or the recovery key.
- **Devices in This Sync:** read-only list of verified devices, their last sync time and who added them. Use *Reset Sync* to revoke a lost device.
- **Backup:** open *Settings → Data → Backup* for *Back Up Now…* or *Restore from Backup…*. Backups run only on demand on iOS, write encrypted `.pestobackup` files via Files (passphrase or recovery key), and restore across Mac, iPhone and iPad (Mac-specific settings are skipped).

## Move to a new iPhone or iPad
The key that opens your history never leaves the device. An iCloud backup or a direct transfer can bring Pesto over, but the new device cannot open the clips that came with it. Move them while you still have the old device:

1. **With a backup:** on the old device, open *Settings → Data → Backup* and choose *Back Up Now…*. Save the file in iCloud Drive and keep its passphrase or recovery key. On the new device, choose *Restore from Backup…*.
2. **With sync:** turn on *Sync* on both devices and pick the same folder. Keep Pesto open on both until your clips appear on the new one.

Clips with secrets move only if you turn that on: *Include Clips with Secrets* for a backup, or *Also sync clips with secrets* in *Sync*. Clips over 10 MB stay behind either way.

If the new device says *Pesto can’t unlock your history*, choose *Restore from Backup…* or *Set Up Sync…* on that screen. Either one removes only the clips that device cannot open, and only after you confirm. *Start With Empty History* does the same without bringing anything back. Sync always starts turned off on the new device. Without the old device, a backup or another synced device, those clips cannot be recovered.

## Delete Pesto
Deleting the app deletes its clips, collections and settings from that iPhone or iPad. Backup files you saved in Files and clips on your other devices stay. To keep your clips, save a backup or sync them first. Pesto reminds you once when you have 100 clips or more with neither Sync nor a backup from the last 30 days.

## Expire a clip
Touch and hold a clip → **Privacy → Set Expiry** (1 hour, 24 hours or 1 week; **Clear Expiry** removes it). Pinned clips wait until unpinned. Deadlines sync across devices, and expiring clips stay out of AutoFill, keyboard and widgets. Clips marked *Burn After Paste* on Mac keep that mark.

## Locking and privacy
- **History Lock:** enable *Lock history with Face ID* (or Touch ID/passcode) under *Privacy*. Widgets and the keyboard hide clips while locked unless *Allow in Widgets and Keyboard while locked* is enabled.
- **Privacy Cover & Screen sharing:** Pesto automatically covers your clips with its theme-matched jar canvas in the App Switcher (and during Control Center/alerts when locked), uniting cleanly with the Lock Screen. Enable *Hide clips while the screen is recorded or shared* (honored by the app and the Pesto keyboard) or tap *Hide clip contents now* for screen shares. Enable *Strip photo metadata when dragging out* under *Privacy* (off by default) to remove GPS, camera and date metadata from photos dragged into other apps.
- **Clear History:** deletes unpinned clips outside collections (syncing across devices when sync is on).

See [Privacy and security](privacy-and-security.md) for the full encryption and storage map.

## What iPhone and iPad do without
- Background clipboard watching and system-wide global hotkeys.
- Direct auto-paste into other apps (use AutoFill, the Pesto keyboard or copy/paste).
- Direct imports from Mac clipboard managers (import on Mac, then sync or restore a backup).

---

[← Using Pesto](using-pesto.md) · [User guide](README.md) · [Keyboard shortcuts →](shortcuts.md)
