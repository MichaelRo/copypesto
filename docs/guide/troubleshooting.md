[← Pesto user guide](README.md)

# Fix Pesto problems

Need help? Open **Settings → General → Support** on Mac (or **Support** in iPhone/iPad Settings) to report a bug, request a feature or email support. GitHub issues are public; use **Report a Security Issue Privately** for security or privacy problems. Pesto never attaches clips or logs automatically.

## Paste does nothing, or only copies
Pesto needs the **Accessibility** permission to paste into other apps. Open *Settings → General* and click *Open Settings…* beside *Accessibility (auto-paste)*. Follow the guide panel beside System Settings; no restart is needed. Without access, Pesto copies the clip and prompts "Press ⌘V to paste". If you ran Pesto from the disk image or Downloads, move it to Applications first.

## Accessibility is on, but paste stopped after an update
macOS can retain a stale entry for an earlier build. Open *System Settings → Privacy & Security → Accessibility*, select Pesto, remove it with **−**, and re-add it via *Settings → General → Open Settings…*.

## Pesto asks about your Keychain
Your history key lives in your login Keychain and normally unlocks silently. Pesto shows a Keychain page before anything else in two cases (macOS prompts only after you click *Continue*):
- **macOS asks for your password:** the key came from a different code signature (version 1.0.0 or a self-built copy; every release since 1.0.1 shares one signature). Enter your Mac login password and click **Always Allow** on the "Pesto Encryption Key" dialog. Clicking *Allow* will prompt again later.
- **Your keychain is locked:** enter your keychain password (usually your login password, or your previous password after a reset). macOS may prompt once more for the key itself.

Your password goes only to macOS. Choosing *Deny* or *Cancel* deletes nothing and leaves the page open with *Try Again*; until unlocked, Pesto cannot read or save clips.

### Backup or sync says "Paused"
Backup and sync use separate Keychain items. Instead of prompting at launch, Pesto pauses the feature and notes it in the menu bar. Open *Settings → Data* and choose *Resume Backup…* or *Resume Sync…* (or *Turn Off Sync*). Click **Always Allow** so access lasts past quit.

## Nothing new is captured
- Check *System Settings → Privacy & Security → Paste from Other Apps → Pesto → Allow* (the menu bar warns "Clipboard Access Limited — Open Settings…" when blocked).
- Check *Settings → Privacy → App exclusions* (password managers are excluded by default).
- Concealed copies from password managers are dropped intentionally.

## Pesto says it couldn't save what you copied
Check for low disk space, free space and copy again (the clipboard still holds your copy). If the alert names your Keychain, quit and reopen Pesto, complete [its Keychain page](#pesto-asks-about-your-keychain) if shown, and copy again.

## The shelf shows a blurred history
History Lock is active. Unlock with Touch ID or your password, or adjust the timeout in *Settings → Privacy → History lock*.

## "Can't unlock your clipboard history"
Pesto could not find its Keychain key (for instance after a Keychain reset) or the key cannot decrypt the store. The alert gives three choices:
- **Quit:** changes nothing so you can recover the key from a Keychain or Time Machine backup.
- **Start With Empty History:** removes the unreadable store and generates a fresh key.
- **Restore from Backup…:** pick a `.pestobackup` file, enter its passphrase or recovery key, preview its contents, and replace the unreadable store only when you click *Restore*. Canceling or entering a wrong passphrase changes nothing.

Starting empty or restoring also turns *Sync* off on this Mac. Turn it on again to join as a new device.

Pesto never deletes history or creates a replacement key silently.

## Two Pesto icons in the menu bar
Two copies are running (such as a release build and a dev build). Run `pkill -x Pesto` in Terminal and open the copy you want.

## Finder still shows an old icon after an update
Pesto re-registers its bundle on first launch of a new version. If Finder or the Dock still caches the old icon, run `killall Finder Dock` in Terminal. Pesto never modifies its own app bundle icon.

## A shortcut doesn't work
Check *Settings → Shortcuts* for a conflict badge and record another combination. Plain-text paste (**⌃⌥⌘V**) also requires plain text on the clipboard and beeps otherwise. To inspect hotkey events, run `log stream --predicate 'subsystem == "net.copypesto.pesto" AND category == "hotkey"'` in Terminal while pressing the key: status `-9878` means another app owns it; no "Pressed" line means macOS never delivered it.

## Sensitive pictures are not blurred, or Describe Image is missing
Both features use Apple Intelligence on **macOS 27 or later**. Picture screening is best-effort and can miss images; right-click any clip and choose **Mark as Sensitive** to blur it manually. Adult links are detected automatically by URL and page title.

## If Pesto quits unexpectedly
On crash, Pesto writes a short diagnostic line to `~/Library/Application Support/net.copypesto.pesto/last-exception.txt`. Include it with *About → Copy Diagnostics* and the latest Pesto entry from *Console → Crash Reports* when filing a bug (review both first if posting publicly).

## Starting over
- *Clear History* (menu bar) deletes unpinned clips outside collections.
- *Settings → Data → Start over → Clear Everything…* deletes pinned clips, collections and snippets too.
- To reset all preferences, quit Pesto and delete `~/Library/Preferences/net.copypesto.pesto.plist`.

---

[← FAQ](faq.md) · [User guide](README.md)
