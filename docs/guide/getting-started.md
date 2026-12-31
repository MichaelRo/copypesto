[← Pesto user guide](README.md)

# Getting started

## Install on Mac
1. Download Pesto from copypesto.net/download and open `Pesto-<version>.dmg`.
2. Drag Pesto onto Applications, then open it from there.
3. If macOS asks whether to open Pesto, choose Open.

Pesto lives in the menu bar. It appears in the Dock only while a regular window is open (such as Settings, About, Welcome, the Clip window, Key Recovery or Clear History).

![The installer window headed Drag Pesto into Applications, with a dotted arrow from Pesto's icon to the Applications folder.](../images/installer.png)

If you open Pesto straight from the disk image or Downloads, it offers to move itself to Applications, open that copy and eject the disk image. Launch at login, updates and auto-paste all need that installed copy. Choose *Don't ask again* to leave it where it is.

## Install on iPhone and iPad
Install Pesto from the App Store. It requires iOS 18 or iPadOS 18 or later.

## First launch
A two-page welcome window walks you through setup in about a minute.

![Pesto's welcome: a small demo of the shelf, one sentence on what Pesto does, and the choice to let it paste for you.](../images/onboarding-welcome.png)

1. **Let Pesto paste for you.** Try the small shelf demo by double-clicking its clips, then grant the Accessibility permission so chosen clips paste straight into the app you were using. Choose *Turn On in System Settings…* to open a guide panel beside System Settings. Before macOS 27.3 Pesto is already in the list, switched off; otherwise drag Pesto's icon from the panel or click **+** and choose Pesto in Applications. The welcome moves on as soon as access turns on, with no restart needed. Pesto never clicks anything in System Settings. If access was already on, choose *Continue*; if the switch looks on but paste fails, remove Pesto with **−** and add it again.

   ![The panel beside System Settings, with the steps, Pesto's icon to drag and a line that says it is waiting for access.](../images/onboarding.png)

   Choose *Not Now* to skip auto-paste. Pesto still records your history and copies chosen clips so you can press ⌘V yourself. See [What Accessibility is used for](privacy-and-security.md#what-accessibility-is-used-for).

   Leaving this page also creates a random encryption key in your login Keychain. Every clip is encrypted with it before touching disk (while History Lock is off, a small owner-only preview of your latest non-secret clip is also kept for the `pesto` command and AppleScript; see [Encryption](privacy-and-security.md#encryption)). Notarized builds create it silently; updates or a locked login Keychain may ask for confirmation (see [Pesto asks about your Keychain](troubleshooting.md#pesto-asks-about-your-keychain)).

2. **Try it here.** Copy the sample line, press **⇧⌘V** and press **Return** to paste it into the practice field. If another app uses ⇧⌘V for plain-text paste, click *Change Shortcut…*. Without Accessibility, press ⌘V after picking the clip. The practice field never shows secrets and clears when closed.

   Below the field you can turn on History Lock (Touch ID or password) and *Launch Pesto at login* (on by default where allowed; Pesto records only while running). *More Options…* exposes copies from other devices (on), link previews (on), retention (90 days to start) and automatic update checks. Reopen these choices any time from *Settings → General → Review Your Setup*. Choose *Done* to finish.

![The welcome's second page: a copied line has landed in the practice field, above the lock and login choices.](../images/onboarding-ready.png)

The welcome works by keyboard alone: **Return** enables permission or continues, **⌘]** skips it, **⌘[** goes back, **⌘Return** finishes and **Esc** closes. Closing on page one brings the welcome back on next launch. Sensitive pictures and links start blurred; change this in *Settings → Privacy*.

## Your first paste
1. Copy a few things with **⌘C** in any app.
2. Press **⇧⌘V** to slide up the shelf.
3. Move with arrow keys (or the mouse) and press **Return** or double-click to paste. Press **Esc** to close without pasting.

## The shortcut to remember
| Shortcut | What it does |
|---|---|
| **⇧⌘V** | Open the shelf. Arrow keys move, Return pastes. (*Settings → General* can open a compact mouse-only menu at the cursor instead.) |

Change shortcuts or add ones for pasting the previous clip and the floating window in *Settings → Shortcuts*. Press **⇧Return** on the shelf (or choose *Paste as Plain Text*) to paste without formatting.

## Updates
Pesto checks for updates automatically. With automatic install on, new versions install when Pesto quits; otherwise Pesto asks first. You can also run *Check for Updates…* from the menu bar.

---

[← Overview](README.md) · [Moving from another app →](moving-from.md)
