# FAQ

## Is Pesto free?

Yes. Pesto is free and open source under the MIT license, with no paid tiers or subscriptions.

## How to see clipboard history on a Mac

macOS 26 or later has one built in: press **⌘Space** to open Spotlight, then **⌘4**. macOS 15 has none. With Pesto, press **⇧⌘V** to open Pesto's shelf along the bottom of the screen. Scroll through recent clips with the arrow keys or trackpad, or start typing to search. Press **Return** or double-click a card to paste it into your active app.

## What is the Mac clipboard history shortcut?

Spotlight's is **⌘Space**, then **⌘4**, on macOS 26 or later. Pesto's is **⇧⌘V** (Shift-Command-V). Change it to any key combination in *Settings → Shortcuts*. The website [compares the two](https://copypesto.net/compare/spotlight/).

## Does it sync between my Mac, iPhone and iPad?

Yes, if you turn it on, on each device (*Settings → Data → Sync with my other devices* on a Mac; on an iPhone or iPad, *Sync* in Pesto's settings). It is off until you do. Pesto keeps encrypted files in a folder in iCloud Drive and merges them on each device, so there is no Pesto server and iCloud sees only encrypted bytes. Deleting a clip on one device deletes it on all, and so does *Clear History*, so sync is not a backup; keep the backup on too. If you edit the same clip's text on two devices before they sync, Pesto keeps the newer edit on the original clip and saves the other version as a separate conflict copy so neither edit is lost; conflicting notes on the same clip are merged together. No iCloud Drive? Choose any folder your devices share. Clips that hold secrets stay on the device that copied them unless you choose *Also sync clips with secrets* (they arrive hidden); clips over 10 MB and a password manager's copy kept under an allowance never sync. Your settings, shortcuts and ignored apps stay on each device. See [Settings](settings.md#data) and [Privacy and security](privacy-and-security.md).

## How does a second device get the key?

Signed releases store the sync key in your iCloud Keychain so a second device joins automatically with nothing typed. Self-signed or local builds (or devices with iCloud Keychain turned off) ask for the recovery key shown when you set sync up, or let a device that is already syncing hand it over: show a pairing code on one and scan it with Pesto on an iPhone or iPad, or compare eight words on both screens. The code holds no key and works once, for five minutes.

## I lost a device or want to start over. What do I do?

*Devices in This Sync* is read-only. To remove a device or start over, choose *Reset Sync*: it gives every device a new key, so a device you no longer have stops receiving clips, and your other devices join again with the new key, through iCloud Keychain or with the new recovery key. *Leave Sync* stops sync on one device and removes only its own files from the folder; its clips stay.

## Can I hide Pesto's icon from the menu bar?

Yes: *Settings → General → Show Pesto in the menu bar*. Then ⇧⌘V (or the
shortcut you chose) opens the shelf, and opening Pesto again from Applications shows Settings, so you can bring the icon
back.

## Pesto's icon is not in my menu bar, though it is turned on

When the menu bar is full (many menu bar apps, or a notch), macOS can leave an icon out. Pesto keeps working: ⇧⌘V (or
the shortcut you chose) opens the shelf, which has a Settings button, and opening Pesto again from Applications shows
Settings, where *Show Pesto in the menu bar* then says so. Quitting another menu bar app, or holding ⌘ and dragging
icons together, makes room.

## Can I turn a shortcut off?

Yes. Every shortcut in *Settings → Shortcuts* has a menu at the end of its row with *Turn Off*, and *Reset to Default*
brings the default back. Pesto refuses a combination macOS already uses, and says on the row when another app holds one.

## I use ⇧⌘V to paste as plain text. How do I do that now?

Pesto uses **⇧⌘V** to open the shelf. Press it, then **⇧Return**: the shelf opens on the newest clip (unless it is showing a
collection), and **⇧Return** pastes it as plain text, so the app you paste into applies its own style, as Paste and Match Style does. It works for
text, code, links and colors. To paste what is on the clipboard now as plain text in one press, use **⌃⌥⌘V**. If you
would rather have ⇧⌘V for something else, record a different shortcut for *Open the shelf* in *Settings → Shortcuts*.

## Is it on the Mac App Store?

No. Pesto for Mac is not on the Mac App Store. Download it from [copypesto.net](https://copypesto.net/download/). It is
signed with an Apple Developer ID and notarized by Apple. The iPhone and iPad app is on the
[App Store](https://apps.apple.com/app/id6836985597).

## Does Pesto send my clipboard anywhere?

Pesto does not upload your history. The few requests it makes are listed in
[Privacy and security](privacy-and-security.md): update checks (and the download, from GitHub, when you accept one),
link previews, which ask the linked site for its title and picture, and the same for the GIF behind a picture copied from a browser (both are on from setup on a new install, off on a Mac that finished setup earlier, and switchable in *Settings → Privacy*),
links you open, such as Maps or a carrier's tracking page, and the optional backup file. If you pick iCloud Drive for
the backup, macOS uploads that encrypted file for you.

## Will it capture my passwords?

Not from password managers: concealed copies are dropped and the common managers are
excluded. Anything else that looks like a card number, key or token is masked on screen. A password copied on its own,
with no label, can look like ordinary text and may not be masked, so copy passwords from a password manager.

## How much space does it use?

By default Pesto keeps 90 days of clips on Mac (30 days on iPhone and iPad), up to 5,000 of them. Change this in
*Settings → Data* (*Keep clips for* and *Keep at most*). Pinned clips are kept.

## What happens to a very large copy?

Pesto keeps text up to 10 MB and pictures up to 100 MB. A file copied in Finder is kept as its location, whatever its size. A bigger copy is
not saved, and the shelf says so (the message stays for two minutes, or until you dismiss it). A copy near the limit takes a moment to process. Masking of secrets
looks at the whole copy.

## Can I move over from another clipboard manager?

Yes. After setup, Pesto offers once to bring over the history of a clipboard manager it finds on your Mac. There are
importers for Paste, Maccy, Alfred, CleanClip, PasteNow, CopyClip, PastePal, Pastebot, Clipy, Flycut and Unclutter, and
*Other File…* reads a CSV, JSON or text file from almost any other manager. See
[Moving from Paste](moving-from.md#moving-from-paste),
[Moving from Maccy or Alfred](moving-from.md#moving-from-maccy-or-alfred),
[Moving from other clipboard apps](moving-from.md#moving-from-other-clipboard-apps) and
[Moving from an app that is not listed](moving-from.md#moving-from-an-app-that-is-not-listed).

## Which macOS versions?

macOS 15 and later. On-device AI needs Apple Intelligence on macOS 26 or later; Describe Image
and picture screening need macOS 27.

## How do I uninstall it?

Quit Pesto, drag it to the Trash, and optionally delete
`~/Library/Application Support/net.copypesto.pesto/` and `~/Library/Preferences/net.copypesto.pesto.plist`. If you installed with Homebrew, `brew uninstall --cask pesto` keeps your settings and history; `brew uninstall --cask --zap pesto` deletes them too (the Keychain key stays behind). To remove
the keys, search Keychain Access for `net.copypesto.pesto` and delete what it finds: the encryption key
(`net.copypesto.pesto.blobKey`, sometimes with a number after it), the device ID an older version may have left (`net.copypesto.pesto.deviceID`) and, if you set up backup, the backup key (`net.copypesto.pesto.backupKey`). Backup
files you saved stay where you put them until you delete them.
