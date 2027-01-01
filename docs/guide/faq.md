[← Pesto user guide](README.md)

# FAQ

## Getting started

### Is Pesto free?
Yes. Pesto is free and open source under the MIT license, with no paid tiers or subscriptions.

### Is it on the Mac App Store?
No. Download Pesto for Mac from [copypesto.net](https://copypesto.net/download/). It is signed with an Apple Developer ID and notarized by Apple. The iPhone and iPad app is on the [App Store](https://apps.apple.com/app/id6836985597).

### Which macOS versions are supported?
macOS 15 and later. On-device AI needs Apple Intelligence on macOS 26 or later; Describe Image and picture screening need macOS 27.

### How to see clipboard history on a Mac
macOS 26 and later include a basic Spotlight history (**⌘Space**, then **⌘4**); macOS 15 has none. With Pesto, press **⇧⌘V** to open the shelf, browse with arrow keys or start typing to search, and press **Return** or double-click to paste. The website [compares Pesto with Spotlight](https://copypesto.net/compare/spotlight/).

## Sync and devices

### Does Pesto sync between Mac, iPhone and iPad?
Yes, when you turn it on per device (*Settings → Data → Sync with my other devices* on Mac; *Sync* in iOS Settings). It starts off. Pesto writes encrypted files to a folder in iCloud Drive (or any shared folder) and merges them locally, with no Pesto server. Deletes and *Clear History* sync across devices, so keep backup on too. Conflicting offline text edits keep the newer edit on the clip and save the other as a separate conflict copy; conflicting notes merge together. Secrets stay local unless you turn on *Also sync clips with secrets* (they arrive hidden). Clips over 10 MB, temporary password-manager allowances, settings, shortcuts and app exclusions never sync. See [Settings](settings.md#data) and [Privacy and security](privacy-and-security.md).

### How does a second device get the sync key?
Signed releases share the sync key via iCloud Keychain automatically. Self-signed builds or devices without iCloud Keychain use the recovery key, an eight-word approval on both screens, or a one-time pairing code scanned inside Pesto on iPhone or iPad (valid for five minutes, holds no key).

### I lost a device or want to start over. What do I do?
*Devices in This Sync* is read-only. Choose *Reset Sync* to issue a fresh sync key so the lost device stops receiving clips; your remaining devices rejoin via iCloud Keychain or the new recovery key. *Leave Sync* stops sync on one device and removes only its files from the folder while keeping its local clips.

## Shortcuts and the shelf

### What is the Mac clipboard history shortcut?
Spotlight's is **⌘Space**, then **⌘4**, on macOS 26 or later. Pesto's default is **⇧⌘V**. Change any global shortcut in *Settings → Shortcuts*, or open its row menu for *Turn Off* or *Reset to Default*. Pesto refuses keys macOS reserves and flags conflicts with other apps.

### I use ⇧⌘V to paste as plain text. How do I do that now?
Press **⇧⌘V**, then **⇧Return** to paste the newest clip as plain text (works for text, code, links and colors). To paste the current clipboard as plain text in one press, use **⌃⌥⌘V**. Or move *Open the shelf* to another shortcut in *Settings → Shortcuts*.

### Can I hide Pesto's menu bar icon (or find it when hidden by a notch)?
Turn off *Settings → General → Show Pesto in the menu bar*. **⇧⌘V** still opens the shelf (which has a Settings button), and launching Pesto from Applications opens Settings. If the icon is turned on but hidden behind a notch or crowded menu bar, quit another menu bar app or hold ⌘ and drag icons closer together.

## Privacy and space

### Does Pesto send my clipboard anywhere?
No. Pesto never uploads your history. Its only network traffic is documented in [Privacy and security](privacy-and-security.md): update checks (and GitHub downloads you approve), optional link previews and browser GIF fetches (on by default for new installs, switchable in *Settings → Privacy*), links you open yourself (Maps, carrier tracking), and optional iCloud Drive sync/backup where macOS uploads encrypted files.

### Will Pesto capture my passwords?
Not from password managers: concealed copies are dropped and common password managers are excluded. Standalone cards, keys and tokens are masked on screen. An unlabeled password copied as plain text may not be detected, so copy passwords from a password manager.

### How much space does Pesto keep, and what happens to very large copies?
By default Pesto keeps 90 days of clips on new installs, up to 5,000 clips (*Settings → Data*). Pinned clips stay forever. Size caps are 10 MB for text and 100 MB for pictures; Finder files store only their path regardless of size. Oversized copies are skipped with a two-minute shelf notice. Secret masking inspects the full copy.

## Moving and uninstalling

### Can I import from another clipboard manager?
Yes. After setup, Pesto offers once to import from any supported manager it detects. Dedicated importers cover Paste, Maccy, Alfred, CleanClip, PasteNow, CopyClip, PastePal, Pastebot, Clipy, Flycut and Unclutter, and *Other File…* reads CSV, JSON or plain text. See [Moving from another app](moving-from.md).

### How do I move my clips to a new iPhone?
Save a backup on the old iPhone or sync both devices before you erase it. An iCloud backup of the iPhone is not enough. See [Move to a new iPhone or iPad](iphone-and-ipad.md#move-to-a-new-iphone-or-ipad).

### How do I uninstall Pesto?
**On iPhone or iPad:** deleting the app deletes its clips. Save a backup first if you want to keep them.

**On Mac:** Quit Pesto, move it to the Trash, and optionally remove `~/Library/Application Support/net.copypesto.pesto/`, `~/Library/Preferences/net.copypesto.pesto.plist` and `~/Library/Group Containers/group.net.copypesto.pesto/` (if present). With Homebrew, `brew uninstall --cask pesto` keeps data; add `--zap` to delete it too (Keychain items remain). To clear Keychain items, search Keychain Access for `net.copypesto.pesto` and remove `net.copypesto.pesto.blobKey` (and any numbered variants), `net.copypesto.pesto.deviceID`, `net.copypesto.pesto.backupKey`, `net.copypesto.pesto.widgetKey`, `net.copypesto.pesto.syncDeviceKeys`, `net.copypesto.pesto.syncDevicePQKeys`, `net.copypesto.pesto.syncKey.*` and any `sync-key.*` items (choose *Leave Sync* or *Reset Sync* first if sync used iCloud Keychain). Backup files stay where you saved them until you delete them.

---

[← Privacy and security](privacy-and-security.md) · [User guide](README.md) · [Fix Pesto problems →](troubleshooting.md)
