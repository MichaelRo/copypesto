# Pesto on iPhone and iPad

Pesto for iPhone and iPad (iOS 18 or iPadOS 18 and later) keeps an encrypted clipboard history on your device and, if you
turn sync on, keeps it in step with your Mac and your other devices through a folder you choose. Every feature is free,
with no account and no subscription.

Pesto does not watch the clipboard in the background on iPhone or iPad, so you add clips yourself: with Paste, the Share sheet,
Shortcuts or the Pesto keyboard. You put them back with AutoFill, the keyboard or a widget.

## Your library
Your clips are cards in one grid. On iPad, a sidebar lists your collections on wider, taller windows (in compact or short freeform windows under 500 pt tall it automatically switches to the chip row to keep the grid roomy), and drag and drop and keyboard shortcuts work as you expect.

![The Pesto library on iPad: collections in the sidebar, clips as cards beside it.](../images/ipad-light.png)

- **Search and Ask Pesto.** Search matches the first 500 characters of each clip, titles, notes, link titles and the
  text inside pictures. Chips filter by kind, time, source app or *Other Devices*. **Ask** turns a sentence into
  filters, with Apple's on-device model where it is available and with built-in rules otherwise. See
  [Search](using-pesto.md#search) and [Ask Pesto](using-pesto.md#ask-pesto).
- **A clip's menu.** Touch and hold a card for a top row of actions (**Copy**, **Share** or **Show**, **Pin**, and
  **Delete**), followed by **Copy As**, **Open With** (for phone numbers, emails, addresses, dates, tracking numbers,
  coordinates and links inside text), **Details** (title, note, tags, and in-place text editing), **Color**,
  **Add to Collection**, and the **Privacy** actions.
- **A clip's details.** Tap **Details** to open the clip: its title at the top, the clip as a card with where it
  came from, when and how long at its foot, then its collection, its tags and a note. Tap any of them and type. A text
  clip's card is its text: tap it to put the cursor there (or tap **Edit Text** for very long text). There is no Save
  button: a change is kept when you move to another field, tap **Done** or open another clip, and **Undo** in the
  banner brings the old text back. Tap **+ Tag** to add a tag, and tap a tag for **Remove Tag**. Tap **Color** to
  pick a color or **Remove Color**. The card shows the color as it does in the library. Once a clip has an expiry, or
  is marked Sensitive or kept as a Secret, a chip says so: tap it to change or clear the expiry, or for **Mark as Not
  Sensitive** or **Not a Secret**, which asks for Face ID or your passcode.
- **Snippets.** A snippet's card is its text too, and Pesto tints its questions as you type. **When you copy** under
  the card lists them: rename one, give it a starting value or remove it. **Insert** adds a question or an automatic
  fill at the cursor. To turn a text clip into a snippet, select the part that changes and choose **Make Question**
  from the edit menu. **Make Snippet…** under the card does the same. Apple's on-device model names the question where
  it is available; otherwise Pesto names it for the kind of value, such as a date, an email or a number. The words you
  selected become its starting value. A snippet saves like any text. If you remove its last question, the clip stays
  pinned and the Undo banner says *No longer a snippet*. **New Snippet** starts one from scratch.
- **GIFs.** Touch and hold a GIF to see it play above the menu, or choose **Preview** to see it larger. With
  Reduce Motion on, Pesto shows the first frame.
- **Pinning and collections.** A pinned clip, or one in a collection, is kept past the retention limits and
  **Clear History**. Drag a card onto a collection chip to file it, or onto **+** to start a new collection. On iPhone,
  touch and hold a collection chip and choose **Hide Collection** to take it off this device's chip bar.
  *Hidden Collections* in Settings brings it back.
  Touch and hold a collection chip to see its full name. At accessibility text sizes, choose **Show Full Name**.
- **Tap a card** to copy it. Pesto copies a secret for this device only and takes it off the clipboard after two
  minutes.

## Adding clips
- **Paste.** Tap the Paste icon in the top bar to save what you copied. Touch and hold **+** to write a note or a
  snippet.
- **Add copies when Pesto opens.** Turn it on under *History & Capture* in Settings. iOS asks each time unless you set
  *Paste from Other Apps* to **Allow** for Pesto. *Open iOS Paste Settings* takes you there. If you add copies
  with Paste on a few days, the library offers to turn it on once.
- **A file you copied on your Mac** shows its name here, not the file. Open it on the Mac.
- **The Share sheet.** Share text, links, pictures, PDFs (up to 10 MB, sealed), `.pesto` collection files (opened straight in the collection importer), and videos or other files (saved as lightweight file cards with video poster thumbnails) from Safari, Photos, Files or any other app to Pesto. Pick any unlocked manual collection right in the Share sheet (or keep *All History*) to file the clip on arrival.
- **Shortcuts, the Action Button and Control Center.** **Add Clipboard to Pesto** works from Shortcuts, the Action
  Button, Back Tap and Control Center ([Automation](automation.md)).
- **The Pesto keyboard.** With Full Access on, it can save what you copy while it is open, and *Save Selection* saves
  the text you selected ([Keyboard on iPhone and iPad](using-pesto.md#keyboard-on-iphone-and-ipad)).
- **Drag and drop.** Drag text, links or pictures onto the grid from another app.

Pesto keeps copies from your Mac or another device that arrive through Apple's Universal Clipboard only while
*Keep copies from other devices* is on, under *Other Devices* in Pesto's settings, beside Sync (*Sync & Devices* on iPad). It is on unless
you turn it off. Clips from your synced devices arrive either way.

## Putting clips back in other apps

![Pesto on iPhone: the library, the Pesto keyboard putting an address into a message, and the widget on the Home Screen.](../images/iphone-light.png)

### AutoFill
AutoFill inserts a text clip, a link or a snippet into a text field without leaving the app you are in. Apple groups all text-insertion providers under *AutoFill & Passwords* in iOS Settings; Pesto never stores, reads or fills passwords, passkeys or one-time codes.

1. In Pesto's settings, open *Keyboard & AutoFill* and follow the setup.
2. In any text field, tap or touch and hold, then choose **AutoFill → Passwords → Pesto** and pick a clip. iOS lists Pesto under *Passwords*, next to Apple's own app.

A snippet that asks for answers asks right inside AutoFill.

The library offers AutoFill once: after you first pin a clip or save a snippet, or after you often copy a clip in
Pesto and switch to another app.

### The Pesto keyboard
The keyboard is off until you add it in the iOS Settings app (*General → Keyboard → Keyboards → Add New Keyboard*).
Without Full Access it types numbers and punctuation. With Full Access it shows your recent clips (newest first),
pinned clips, snippets and the collections you choose under *Keyboard & AutoFill*. Its search page types only into Pesto's own search field, never into the app behind it, and keeps the keyboard's size. The return key shows a magnifying glass while you type (and **Done** when the field is empty); tap it to go back to the clips with only the matches showing, and the search stays as a chip at the start of the row. Tap the chip to change the search, or its clear button to see all your clips again. Or type what you are looking for, such as "links from last week",
and tap **Ask** in front of the matches: Pesto turns the words into filters, and the chip shows what it found. Only
what you typed goes to Apple's on-device model, and only with Pesto's Apple Intelligence switch on; otherwise simple
built-in rules answer. It makes no network requests.
[Keyboard on iPhone and iPad](using-pesto.md#keyboard-on-iphone-and-ipad) covers its size and *Save automatically*.

## Widgets
Add the **Recent Clips** widget to your Home Screen or Lock Screen. Edit it to show recent clips, pinned clips or one
collection. While *Clips in widgets* is on and history is unlocked, a newly added widget shows your clips right away without needing to reopen Pesto first. Tapping a widget clip opens `pesto://clip/<id>` so Pesto copies it back safely. The Lock Screen widget follows iOS privacy settings and shows a placeholder when iOS hides its contents.
Secrets and explicit clips never appear in a widget. *Clips in widgets* turns them off: under
*Extensions* in Pesto's settings on iPhone, on the *Privacy* page on iPad.

## Pesto's settings
Tap *Settings* in the library. On iPad the pages are listed in a sidebar beside the one you are reading: Appearance,
History & Capture, Privacy, Sync & Devices, Keyboard & AutoFill, Snippets, Data and Support. On iPhone the same sections are one
list.

## iPad keyboard shortcuts

With a hardware keyboard on iPad, hold **⌘** to see Pesto's shortcuts:

| Shortcut | What it does |
|---|---|
| **⌘1** to **⌘9** | Copy the first nine clips directly |
| **Return** | Copy the focused clip (or toggle selection while selecting) |
| **Space** | Open details for the focused clip |
| **Esc** | Exit search |
| **⌘N** | Create a new note |
| **⌘F** | Focus search |
| **⌘I** | Show or hide clip details |
| **⌘,** | Open Settings |
| **⇧⌘C** | Copy the focused clip (or all selected clips) |
| **⇧⌘P** | Pin or unpin the focused clip |
| **⌘⌫** | Delete the focused clip |

## Sync and backup
- **Sync.** Open *Sync* in Pesto's settings, turn it on and choose a folder, such as one in iCloud Drive. Each device
  writes encrypted files there and merges the others'. If two devices edit the same clip offline, Pesto keeps the
  concurrent edit as a sync conflict copy so neither edit is silently lost. There is no server and no account. Deleting a clip deletes it on
  every device, so sync is not a backup.
- **Adding a device with a pairing code.** If this iPhone needs the sync key, tap *Scan Pairing Code…* and point the
  camera at the code your Mac shows (Settings → Data → Sync → *Show Pairing Code…*); the Camera app can't read it.
  Click *Allow* on the Mac, and your clips arrive. To add a new Mac, show the code on the Mac and scan it here, then tap
  *Allow*. To add another iPhone or iPad, tap *Show Pairing Code…* here and scan it there. A code works once, for five
  minutes, holds no key, and steps aside while the screen is recorded until you tap *Show Code*. Without a camera, use
  *Compare Words with Another Device…* or the recovery key.
- **Devices in This Sync.** The *Sync* settings list this device first, then each device whose signed details it has
  checked, with its kind, when its last change arrived and which device added it. A device whose files disappear without
  leaving stays listed with *No changes received since* a date. The list is read-only: to remove a device, reset sync.
- **Backup.** Open *Backup* under *Data* in Settings and choose *Back Up Now…* or *Restore from Backup…*. Files saves
  the backup, encrypted with a passphrase or your recovery key. It opens on any iPhone, iPad or Mac, and settings stay
  on each device. Pesto never backs up in the background on iPhone and iPad.

## Expire a clip

Touch and hold a clip, then choose **Set Expiry**. Choose one hour, 24 hours or one week. **Clear Expiry** removes
the deadline. A pinned clip stays until you unpin it. The deadline syncs with the clip, and a device removes the clip
when Pesto is active. Clips with deadlines stay out of AutoFill, the keyboard and widgets. A secret or a sensitive
clip can expire too, as on the Mac. A clip marked Burn After Paste on the Mac keeps that mark.

## Locking and privacy
- **The History Lock.** Turn on *Lock history with Face ID* (or Touch ID, or your passcode) under *Privacy* in Settings.
  While it is locked, widgets and the keyboard show no clips unless you turn on *Allow in Widgets and Keyboard while
  locked*.
- **Screen sharing.** *Hide clips while the screen is recorded or shared* covers your cards while a recording or share
  runs, and *Hide clip contents now* covers them by hand.
- **App Switcher.** Pesto covers itself with its jar when you leave it, so your clips are not in the App Switcher's
  picture. With the History Lock on, it is also covered while you swipe through the switcher and while Control Center or
  an alert is open.
- **Clear History** in Settings deletes clips that are not pinned and not in a collection (on your synced
  devices too, while sync is on), after you confirm.

[Privacy and security](privacy-and-security.md) lists what Pesto keeps and where, on every device.

## What iPhone and iPad do without
- Watching the clipboard in the background, and global shortcuts.
- Pasting into another app for you. Use AutoFill, the keyboard or copy and paste.
- Importing from other clipboard managers. Import on your Mac, then sync or restore a backup.
