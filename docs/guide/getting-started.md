# Getting started

## Install
1. Download Pesto from copypesto.net/download, and open `Pesto-<version>.dmg` from your Downloads folder.
2. The window shows Pesto, a dotted arrow ending in a basil leaf, and your Applications folder. Drag Pesto onto Applications,
   then open it from there.
3. If macOS asks whether to open Pesto, choose Open.

Pesto lives in the menu bar; it shows in the Dock only while Settings, About or the setup window is open.

![The installer window headed Drag Pesto into Applications, with a dotted arrow from Pesto's icon to the Applications folder.](../images/installer.png)

If you open Pesto straight from the disk image or the Downloads folder instead, it offers to move itself to Applications,
open the copy and eject the disk image. Launch Pesto at login, updates and the paste permission all need that one installed
copy. Choose *Don't ask again* to keep it where it is.

## Install on iPhone and iPad

Install Pesto from the App Store. It requires iOS 18 or iPadOS 18 or later.

## First launch
A welcome window opens with two pages. It takes about a minute.

![Pesto's welcome: a small demo of the shelf, one sentence on what Pesto does, and the choice to let it paste for you.](../images/onboarding-welcome.png)

1. **Let Pesto paste for you.** A short demo shows the shelf; double-click its clips to try it. Then Pesto asks for the
   Accessibility permission. With it, the clip you pick lands where you were typing. Choose *Turn On in System
   Settings…* and a small panel appears beside System Settings with the steps for your version of macOS. Before macOS
   27.3 Pesto is already in the list, switched off, and you only turn on its switch; if it isn't there, drag Pesto's
   icon in from the panel, or click **+** and choose Pesto in Applications. When the permission is on, the panel says so
   and the welcome moves on. You don't have to restart Pesto. Pesto never clicks anything in System Settings. If you
   allowed Pesto before, the page says *Auto-paste is already on*: choose *Continue*. If the switch looks on but Pesto
   still can't paste, take Pesto out of the list with **−** and add it again.

   ![The panel beside System Settings, with the steps, Pesto's icon to drag and a line that says it is waiting for access.](../images/onboarding.png)

   Choose *Not Now* to go on without it. Pesto still keeps your history, and picking a clip copies it so you can press ⌘V
   yourself. [What Accessibility is used for](privacy-and-security.md#what-accessibility-is-used-for) says exactly what Pesto does with it.

   Leaving this page also creates the encryption key: a random key stored in your login Keychain, with which everything you
   copy is encrypted before it is written to disk (while History Lock is off, a small owner-only preview of your latest non-secret clip is also kept for the `pesto` command and AppleScript; see [Privacy and security](privacy-and-security.md#encryption)). On a notarized build macOS creates it silently; after an update or
   reinstall macOS may ask you to allow Keychain access. Only if your login Keychain is locked
   does the page ask you to unlock it first; [Pesto asks about your Keychain](troubleshooting.md#pesto-asks-about-your-keychain) says more.
2. **Try it here.** Copy the sample line, press ⇧⌘V (or your own shortcut) and press Return: the clip lands in the field on
   the page. Some apps use ⇧⌘V for "paste without formatting"; *Change Shortcut…* opens the setting. Without the permission
   there is one more step, ⌘V, and *Turn On…* is still there. The field never shows a secret, and it is emptied when the
   window closes.

   Below it are two choices: lock your history with Touch ID (or your password), and *Launch Pesto at login*, which starts on when this Mac allows
   it. Pesto only remembers what you copy while it is running. *More Options…* adds copies from other devices, link previews, how
   long clips are kept (90 days to start) and automatic update checks. Link previews and copies from other devices start on.
   *Settings → General → Review Your Setup* shows all of these again later. Choose *Done* when you are ready.

![The welcome's second page: a copied line has landed in the practice field, above the lock and login choices.](../images/onboarding-ready.png)

The welcome works from the keyboard alone. On the first page **Return** turns the permission on (or continues, if it is on) and
**⌘]** goes on without it. On the second, **⌘[** goes back and **⌘Return** is *Done*. **Esc** closes the window. If you
close it on the first page, the welcome comes back at the next launch.

Sensitive pictures and links are blurred by default; you can hide or show them instead in *Settings → Privacy*.

## Your first paste
1. Copy something (⌘C) in any app. Do it a few times.
2. Press **⇧⌘V**. The shelf slides up from the bottom of the screen with your recent copies.
3. Use the arrow keys (or the mouse) to pick a clip and press **Return**, or double-click it. Pesto pastes it into the app you were in.

Press **Esc** to close the shelf without pasting.

## The shortcut to remember
| Shortcut | What it does |
|---|---|
| **⇧⌘V** | Open the shelf. Arrow keys move, Return pastes. (*Settings → General* can open a small mouse-only menu at the cursor instead.) |

You can change it in *Settings → Shortcuts*, where you can also record shortcuts for pasting the previous copy and for the floating window. To paste without formatting, choose *Paste as Plain Text* in a clip's menu.

## Updates
Pesto checks for updates on its own. When you have it download and install them automatically, a new version installs when Pesto next quits; otherwise it asks first. You can also choose *Check for Updates…* from the menu
bar icon.
