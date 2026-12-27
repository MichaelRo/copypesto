# Fix Pesto problems

In iPhone or iPad Settings, scroll to **Support**. On Mac, open **Settings → General → Support**. There you can report a bug,
request a feature, or email support. GitHub issues are public. Use **Report a Security Issue Privately** for a security
or privacy problem. Pesto attaches no clipboard contents or diagnostic data.

## Paste does nothing, or only copies
Pesto needs the **Accessibility** permission to paste into other apps. In Pesto's own Settings, choose *General* and use
*Open Settings…* beside *Accessibility (auto-paste)*. A small panel beside System Settings has the steps, and says when it
worked; you don't have to restart Pesto. Without the permission Pesto puts the clip on the clipboard and shows "Press ⌘V to paste". If you opened Pesto from the disk image or the Downloads folder, move it to
Applications first: the permission and updates need that one installed copy.

## Pesto is switched on in Accessibility, but paste stopped working after an update
macOS can keep the old entry for a copy of Pesto it no longer recognizes, so the switch looks on but does nothing. Open
*System Settings → Privacy & Security → Accessibility*, select Pesto, and remove it with the **−** button. Then add
it again: in Pesto's Settings, choose *General* and use *Open Settings…* beside *Accessibility (auto-paste)*.

## Pesto asks about your Keychain
Your clips are locked with a key in your login Keychain. Pesto reads it by itself, so most people never see this page. It
appears before anything else in Pesto in two cases, and macOS asks only after you press *Continue*:
- **macOS will ask for your password.** The key was made by a copy of Pesto with another signature: version 1.0.0 (every
  release since 1.0.1 has the same signature) or a copy you built yourself. Enter your Mac login password in the macOS
  window and click **Always Allow**. The window mentions "confidential information" and "Pesto Encryption Key": that is
  the key to your clips, nothing else. If you click *Allow* instead, macOS may ask for the same key again.
- **Your keychain is locked.** Enter the keychain's password in the macOS window. It is usually the one you log in with. After
  a password reset it can still be the old one. macOS may then ask once more, for the key itself.

Your password goes to macOS, never to Pesto. If you click *Deny* or *Cancel*, nothing is deleted and the page stays:
choose *Try Again* when you are ready. Until then Pesto can't show your clips or keep new ones.

### Backup or sync says "Paused"
Backup and sync have keys of their own, and macOS can want your OK for those too. Pesto doesn't ask at launch. The feature
pauses, and the menu bar shows "Backup Paused — Open Settings…" or "Sync Paused — Open Settings…". In *Settings → Data*, choose
*Resume Backup…* or *Resume Sync…* (or *Turn Sync Off*). Pesto says what macOS will ask before it does. Click **Always Allow**: *Allow* lasts
only until you quit Pesto.

## Nothing new is captured
- macOS may be blocking clipboard reads: *System Settings → Privacy & Security → Paste from Other Apps → Pesto → Allow*.
  The menu bar shows "Clipboard Access Limited — Open Settings…" when this is the case.
- The app you copied from may be on the exclusion list (password managers are). Check *Settings → Privacy → App exclusions*.
- Concealed copies (a password manager's "copy password") are dropped on purpose.

## Pesto says it couldn't save what you copied
Your disk may be full. The copy is still on the clipboard, so you can paste it, but it is not in your history. Free some
space, then copy it again. If the message names your Keychain instead, Pesto could not use the key that
opens your history. Quit and reopen Pesto, follow [its Keychain page](#pesto-asks-about-your-keychain) if it appears, and copy it again.

## The shelf shows a blurred history
The history lock is on. Authenticate with Touch ID or your password. Change it in *Settings → Privacy → History lock*.

## "Can't unlock your clipboard history"
Pesto could not find its encryption key in your Keychain (for example after a Keychain reset), or the key it found does
not open your history. Your old history cannot be read without the key. The alert offers three choices:
- *Quit*, if you want to look for the key first (a Keychain or Time Machine backup). Nothing is changed.
- *Start With Empty History*, to continue with a new key and an empty shelf.
- *Restore from Backup…*, to choose a Pesto backup file, enter its passphrase or recovery key and see what it holds. Only
  when you press *Restore* does Pesto replace the history it can no longer read with the backup, in one step. A wrong
  passphrase or *Cancel* changes nothing and brings the alert back.

Starting empty and restoring both delete the history Pesto can no longer read; nothing is deleted before then. Pesto will
not create a new key behind your back.

## Two Pesto icons in the menu bar
Two copies are running (for example one from a download and one from a development build). Quit both from the Terminal
with `pkill -x Pesto`, then open the one you want.

## Finder still shows the old Pesto icon after an update
Pesto asks macOS to read its own bundle again the first time you open each new version, which replaces the icon Finder remembers. If Finder or the Dock still shows the old one, run `killall Finder Dock` in Terminal; both restart on their own. Pesto never changes the icon of its own file.

## A shortcut doesn't work
Another app may already use it. *Settings → Shortcuts* shows a conflict warning when another app holds the key; record a
different combination there. The plain-text shortcut (⌃⌥⌘V) also requires plain text on the clipboard and beeps when there is none. If you are debugging a hotkey issue, run
`log stream --predicate 'subsystem == "net.copypesto.pesto" AND category == "hotkey"'` in Terminal, press it, and
include what it prints: "Registered Paste as plain text: status -9878" means another app owns it, and no "Pressed" line
means it never fired.

## Sensitive pictures are not blurred
Picture screening uses your Mac's on-device model, so it works only on a Mac with Apple Intelligence turned on (macOS 27), and it is best-effort: it can miss things. Right-click a clip and choose **Mark as Sensitive** to blur one yourself. Links to adult sites are detected automatically by their address and page title.

## Describe Image isn't offered
It appears only on a Mac with Apple Intelligence turned on, running macOS 27 or later.

## If Pesto quits unexpectedly
Pesto writes the reason to `~/Library/Application Support/net.copypesto.pesto/last-exception.txt` the next time it crashes.
Please include that file and the output of *About → Copy Diagnostics* when you report the problem. For a crash, the
newest Pesto entry under *Console → Crash Reports* helps too. Both are public if you post them in an issue, so read them first.

## Starting over
*Clear History* in the menu bar removes unpinned history outside collections. *Settings → Data → Start over → Clear Everything…* removes pinned clips, collections, and snippets too. To reset every setting, quit Pesto and remove
`~/Library/Preferences/net.copypesto.pesto.plist`.
