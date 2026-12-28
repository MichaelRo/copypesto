# Pesto settings, pane by pane

Open Settings from the menu bar icon. There are seven panes, each about one topic and each opening with a short header, and
a search field at the top of the sidebar that finds any setting, whichever pane it is in: choosing a result opens the
pane, scrolls to the setting and highlights it for a moment. The defaults suit most people.
The same few rules hold on every pane: a setting shows its state on its own control, information follows settings,
and anything that deletes comes last.

On iPhone and iPad, **Add copies when Pesto opens** controls automatic capture. Settings shows the last observed result
(**Working** with the last time it added a clip, **Last read was blocked**, or **Not tested yet**), kept across
launches. Tap **Open iOS Paste Settings** to change the system's **Paste from Other Apps** setting.

## General
![The General pane of Pesto's settings: launch at login, the menu bar icon, how the shelf opens and update checks.](../images/settings-general-light.png)

The header shows the version and opens **About Pesto**.

- **Review Your Setup**, the first row, opens the choices from setup again with their switches: launch at login, update checks, the History Lock, link previews, copies from other devices, screen sharing, how long clips are kept, backup and sync. *Worth a look* at the top lists up to three that may matter to you, each with the reason, such as "Pesto skipped 5 copies from your other devices in the past two weeks." That count comes from this Mac alone and says how many, never what. A permission that is off shows there too. A row you leave as it was does not come back to the top. When nothing needs a look, the sheet says you're all set.
- **Launch Pesto at login**, **show Pesto in the menu bar** and **check for updates automatically** (Pesto asks copypesto.net
  whether a new version exists; the request carries Pesto's version and your IP address, and nothing from your clips), with **install updates automatically** (on, a new version installs when Pesto quits; off, Pesto asks first), when it last checked and a **Check Now** button. If a check you start finds a new version and Pesto installs updates by itself, a notice under the menu bar says it is ready; click it to restart now, or the update installs when Pesto next quits. While an update is waiting, the menu bar menu and this pane offer **Restart to Update** and **What's New** (the release notes page lists every version, so you see everything you skipped). With the menu bar icon hidden, the shelf
  shortcut still opens Pesto, and opening Pesto again from Applications shows Settings. If macOS refuses to register
  Pesto as a login item, the switch says why.
- **Shelf:** *Open a small menu at the cursor* (off by default): on, in a text field the shortcut shows your last five copies by the cursor, for the mouse only (arrow keys and Return go to the app you are typing in); off, it always opens the full shelf, which works
  fully from the keyboard. On the shelf a click only focuses a clip; a double click pastes it.
- **Show suggestions on the shelf** (on by default): Pesto notices clips you paste often and offers a shortcut for a clip you paste on three or more different days, suggests a snippet when clips differ only in a few words, and tidies unused shortcuts. It uses the days a clip was pasted and how alike clips are, kept on this Mac. If you choose No Thanks, Pesto asks again about that clip only after you have used it twice as much and thirty days have passed, and never after a second No Thanks. Reset Suggestions re-arms all suggestions and clears past declines.
  The shelf may also offer something your own numbers point to, once each. On a Mac set up before they were offered, it may offer to keep copies from your other devices or to show link previews. If you open the shelf from the menu bar, it shows the shelf shortcut. With 10 pinned clips and no backup, it offers to set one up. When you do something by hand, it points to the faster way. That means the shortcut for the clip before the last, the plain-text shortcut, or Paste One by One. A week passes between two of these, and No Thanks is final.
- **Copy and paste:** Play sounds on copy and paste (off by default), *Save pictures to*, and *Double-press ⌘C to append to the last clip* (off by default; it needs Accessibility).
- **Floating window:** *Paste from the floating window* chooses whether a click or Return in the floating window pastes the clip or only copies it.
- **Apple Intelligence:** one switch, on by default, over every on-device AI feature: Summarize, Translate and Extract;
  Describe Image; picture screening for the content filter; and sentence understanding in Ask. It shows whether this Mac
  is ready. Off, the AI actions are grayed out. There is no account and no key, and nothing you copy leaves your Mac.
- **Widgets:** enables the Recent Clips desktop widget on widget-signed Mac builds (tapping a widget tile opens `pesto://clip/<id>` so Pesto copies the clip safely; locked while the History Lock is on).
- **Permissions:** the status of the permission Pesto needs to paste for you, with buttons that open the right System
  Settings pane.
- **Support:** opens fixed GitHub forms for bugs, feature requests, or questions, or starts a blank email to support; nothing from your clips, logs, or device details is included.

## Appearance
![The Appearance pane: the theme, Match App Icon, card size, shelf and accent color choices.](../images/settings-appearance-light.png)

A picture of the shelf stays at the top of the pane and follows every choice below it.

**Shelf surface** is a pair of small pictures too. *Solid* (the default) draws the shelf on a plain ground in your theme's color, the same on every desktop. *Glass* lets a little of the desktop show through. Reduce Transparency in System Settings always gives Solid, and the pane says so. **Shelf position** is a pair of small pictures, like Light and Dark. It puts the shelf at the *Bottom*, resting on the Dock (the default), or *Top*, hanging from the
menu bar at the top of the screen (below the notch, if your Mac has one). It slides in from that edge, and the hover card opens on the side away from it.

![The shelf on Glass: the cards sit on a see-through shelf that shows a little of the desktop.](../images/shelf-glass.png)

**Theme** sets the look in one choice: Basil (Pesto as it has always looked), Parmesan (warm
cream with a gold accent), Pine nut (sand and toasted amber) or Mortar (cool stone and sage). Each card is drawn half light and half dark, so you see
the theme as it will look either way. A theme sets the accent and, while **Match App Icon** is on, the app icon that
goes with it (Parmesan, Pine nut and Mortar also put a light wash over the shelf, and every theme sets its color on the shelf), and you can still change the accent on its own afterwards. The themes are checked so that no
two look alike and every one keeps its text and accent readable in light and dark. **Match App Icon** sits under the themes (on by default): when it is on, Pesto's jar icon in the Dock and the app switcher follows the theme while a Pesto window is open, with the theme's own jar colors and p; turning it off leaves the current icon as it is when you switch themes. Finder and Launchpad always keep the default Basil icon, because changing the icon of the installed app would break its code signature.

![The shelf in the Parmesan theme: a warm cream wash and a gold accent.](../images/theme-parmesan-light.png)
![The shelf in the Mortar theme: cool stone and a sage accent.](../images/theme-mortar-light.png)

**Cards:** one slider, with ticks at Small, Medium and Large (160 to 240 points wide; letting go near a tick lands on
it). The text on a card grows and shrinks with it. **Light and dark:** light, dark or follow the system, each shown in the current theme. **Accent color:** the
theme's own (the first swatch, named under the row), Blue, Purple, Pink, Red, Orange, Graphite, or *Other* for any color
(the color panel closes when you choose a preset). **Dark mode:** *Use another theme in dark mode* gives dark its own
theme; when **Match App Icon** is on, the app icon follows the theme you picked for light.

## Privacy
![The Privacy pane: the history lock, apps Pesto ignores, and what is blurred or kept hidden.](../images/settings-privacy-light.png)

- **Your clips stay on this Mac:** the promise, in one card: the encryption (a key in your login Keychain), that your
  clips are not uploaded, that AI runs on this Mac, what the update checks do, and the state of your backup.
- **History lock:** Touch ID or your password, and one setting, *Ask for Touch ID again after* (1, 5, 15 minutes or 1 hour),
  for how long a Touch ID or password stays good: the lock closes again that long after you last unlocked it, and showing a hidden clip,
  and, with the History Lock on, backups and exports ask again after it. Clearing everything and showing the recovery key always ask. Turning the lock
  off asks for Touch ID or your password.
- **App exclusions:** apps Pesto never captures from. Add any app with *Add App…* or from the apps running now, and
  remove it again whenever you like. Password managers are always on the list; *Allow…* on a row (after Touch ID or your
  password, unless you confirmed recently) lets Pesto keep what you copy from that app for 15 minutes, 1 hour, 4 hours or until Pesto quits. What is
  kept is hidden on the shelf as a "Credential" (it may be a username or a password) until you click the eye or choose
  *Show*. It is removed when the allowance ends, and at the latest a day after you copied it; whatever is still kept
  when Pesto starts is removed then. Pin a clip to keep it.
- **Learned from your choices:** what *Treat as Secret*, *Not a Secret*, *Mark as Sensitive* on a link and *Always
  Cover Clips from* an app taught Pesto on this Mac: a site or an app by its name, a text as "A copied text" with the
  app it came from and the date. *Show* on a text rule asks for Touch ID or your password and then shows up to 500
  characters of that text from your history, until you choose *Hide* or leave the pane; once the clip is gone it says
  "Not in your history now." *Add Rule…* adds a site or an app by hand — adding a site rule covers matching links (and browser GIF stills) already in your history right away too, and says how many were covered. *Forget* removes one, *Forget All…* removes
  everything, and *Learn from my choices* turns learning off (what was learned stays listed but is not used).
- **Other devices:** whether copies from your iPhone, iPad or another Mac signed in to the same Apple Account (they reach
  your Mac through Universal Clipboard) are kept in your history. On from setup on a new install; a Mac that finished setup earlier keeps it off until you turn it on. On, those clips get a phone icon and
  the **Other Devices** chip in the search filter bar shows only them. The chip stays in search while any such clip is in
  your history, even after you turn the setting off. Photos and files copied on another device are not kept: macOS keeps
  them where Pesto may not read them and deletes them as soon as the clipboard changes (⌘V still pastes them, and they
  count under Left out of your history).
- **Left out of your history:** how many copies from excluded apps, concealed sources and other devices were ignored
  (counts only, never what was copied), with a button to reset them.
- **Sensitive content:** choose **Show**, **Blur**, **Hide**, or **Strict** under **Explicit pictures and links**.
  Blur is the default. Strict hides previously flagged clips and skips new flagged links and pictures or GIFs
  that Pesto cannot verify. Link checks use the address, and picture screening uses Apple's on-device model.
- **Screen sharing:** *hide contents during screen sharing* (it looks for a mirrored display, a known sharing or
  recording app being open, or the sharing bar of Chrome, Firefox, Edge, Brave or Arc; it cannot see a share of one tab or one
  from Safari; for those, choose *Hide Clip Contents* in
  the menu bar, in Shortcuts or with the shortcut you record in Shortcuts). After a browser share, clips stay covered until
  the browser quits or you choose *Show Clip Contents* on the shelf or in the menu bar.
- **Other devices & Network:** Universal Clipboard (*Keep copies from other devices*), *Hide contents during screen sharing*, and *Load link previews* (on from setup on a new install; a preview asks the linked site for its title and picture).

[See the Mac content filter with Strict selected.](../images/settings-strict-content.png)

On iPhone and iPad, **Explicit pictures and links** offers the same choices. On Mac, a previously enabled
**Skip Sensitive Media** switch carries over to **Strict**. Choose Show, Blur, or Hide to change it.

## Shortcuts
![The Shortcuts pane: a recorder for each global shortcut, with the keys of the shelf listed below.](../images/settings-shortcuts.png)

Keys that work in every app, and the keys that work on the shelf.

- **Everywhere:** click a shortcut, then press the new keys. It needs ⌘, ⌥ or ⌃; Esc cancels. Pesto pauses its own
  shortcuts while you record, so you can record the combination you have now. It refuses a combination another Pesto
  shortcut or macOS already uses (and says which), and warns on the row when another app holds one. The menu at the end of each row has *Change…*, *Reset to Default* and *Turn Off*. The global shortcuts are *Open the shelf* (⇧⌘V), *Paste as plain text*
  (⌃⌥⌘V); *Paste the previous clip* (it was ⌥⌘V on installs before this changed, and those keep it), *Show or hide the
  floating window*, *Pause or resume capturing* and *Hide or show clip contents* start unset.
- **Pinned clip shortcuts:** pinned clips can each get ⌃1 to ⌃9. Choose one from a clip's menu (choosing a shortcut pins
  the clip, and unpinning it frees the shortcut); the list shows which clips have one, with a Remove button. Pesto can also offer a shortcut on the shelf for a clip you paste often, and suggest freeing an unused one (Settings → General, Show suggestions on the shelf).
- **On the shelf:** the keys that work while the shelf is open (arrows, Return, Space, ⌘K and the rest). They are fixed.

## Collections
![The Collections pane: the list of collections, with a button to create one.](../images/settings-collections.png)

Create, edit, reorder (drag) and delete collections, and build smart collections from rules. *Import…* reads a `.pesto` collection file (or a `.json` one from an earlier version); a collection's *Export Collection…* writes one, with pictures but never a secret or a file clip (see [Using Pesto](using-pesto.md)). Pesto also suggests smart
collections, which fill themselves and never move a clip out of the collection it is in: **From your clips** (Links,
Code, Pictures, Colors and Files when you have enough of them, the apps most of your clips come from, and other
devices), each with how many clips match; **Topics**, groups of clips about the same thing, found on this Mac; and
**Starters** while your history is short. Suggested collections carry a *Smart* label. *Add* creates one and the **x** stops a suggestion from coming back. They appear
when you open the pane, so there is nothing to press. *Add Collection* is in the pane's header.

## Snippets
![The Snippets pane: your saved snippets with their placeholders, and a button to add one.](../images/settings-snippets.png)

Text you paste again and again. *Edit* (or a double click) opens the snippet in its Clip window, in front of Settings, which stays open and lists the change when you close the window. *Add Snippet* opens a new one at the top of the
list: a name, the text, menus for questions and fills, and *When you paste* with the questions it asks.
A snippet holds at least one placeholder, which is filled in or removed when you paste it. A new snippet asks for one before it is added. Esc cancels and ⌘Return adds it.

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

A name Pesto does not know, such as `{{name}}`, pastes as typed. Only a snippet is filled in, so other text that holds double braces pastes as you copied it. After a plain-text paste, the caret lands where `{{cursor}}` was.

**Starters** are templates to begin with, and **From your clips** offers text you have
pasted from the shelf more than twice (*Make Snippet*). *Add Snippet* is in the pane's header. The editor's *Add Question…* menu adds a
question that is asked when you paste, and *Suggest Names* renames the fields of a snippet made from similar clips with the on-device model.
The pane runs in that order: **Your snippets**, **Starters**, **From your clips**, then **Placeholders you can use**, shown, with a *See the guide* link, then the two settings below. All the tokens are in [Using Pesto](using-pesto.md#snippets).

![The Snippets pane scrolled down: the Placeholders you can use section lists each token with its meaning, above the Remember fill-in values setting.](../images/settings-snippet-placeholders.png)
- **Remember fill-in values** (on by default): a fill-in starts with what you typed last time. The values are kept with the snippet, encrypted
  like its text. Turning it off erases them.
- **Suggestion statistics:** how many suggestions the shelf has shown and how you answered them, counted on this Mac from the list it already keeps. *Copy Summary* copies plain numbers you can paste into an issue; nothing is sent anywhere.

## Data

On iPhone and iPad, *Export History (JSON)…* asks for device authentication each time when the History Lock is on.
The export leaves out clips in collections locked on this device.
![The Data pane: where your clips are, backup, import from another app, export, and Clear Everything.](../images/settings-data.png)

The top shows your clip count, the space Pesto's folder takes on disk and your oldest clip, and follows new copies. The form starts with History, followed by Backup and Sync.

- **History:** how long to keep clips (1 day to forever; default 90 days on Mac, 30 days on iPhone and iPad) and how many (default 5,000); pinned clips are
  never removed. Clear history when the screen locks, or on quit.
- **Backup:** a card with the switch *Back up this Mac*, one sentence and the buttons. Turning the switch on opens the same set-up sheet as *Set Up Backup…* (a folder and a way to unlock the file come first), and canceling leaves it off. It is off until you set it up, and it is per Mac. It keeps one encrypted file
  of your clips (with their pins and their place in a collection), snippets, collections and settings, which you can restore on any Mac. A backup never
  changes another Mac, and it is not sync: a clip you delete on this Mac stays in the file until the next backup, and
  another Mac gets it only if you restore the file there. Turning the switch on opens a short set-up: choose where the
  file goes (iCloud Drive is suggested, or any folder), how it is protected (a passphrase, or a recovery key only, which
  needs no passphrase to remember but must be kept safe), whether clips that hold secrets are included, and whether it
  *backs up automatically*: then Pesto rewrites the file a few minutes after your history changes, at most once an
  hour, and with that off it writes only when you press *Back Up Now*. Once it is on, a status line says when it last
  ran and, if something is wrong (the folder is gone, the history looks smaller than the backup), says so and what to
  do. After *Clear Everything* with the backup kept, it is paused until you press *Resume Backup…*. If macOS wants your OK for the key of your backup or of sync, that feature is paused too: *Resume Backup…* or *Resume Sync…* says what macOS will ask, then asks. *Show Recovery
  Key…* shows the key again (after Touch ID or your password) so you can copy it or save it as a file. *Change…* beside the folder writes the backup in another folder (and is the fix when the folder is gone); the old file stays where it was until you delete it, and a folder that holds a backup this Mac cannot open is refused. *Include
  clips with secrets* can be turned on or off later; a copy kept from a password manager under an allowance is never
  included, and neither are clips over 10 MB, such as large pictures. Each backup keeps the file it replaces as a
  previous copy beside it. The backup carries your settings too (never the history lock, the screen-sharing blur or
  the excluded apps). *Restore from Backup…* (any backup file, with the passphrase or the recovery key; double-clicking a `.pestobackup` file in Finder opens the same sheet with the file filled in) shows what
  the file holds first and counts what it would do ("Up to 40 clips would be added. 12 were already here."), adds only
  what you do not already have, never reorders your history, and warns you if the file is older than your last
  backup. *Restore settings too* is on by default; settings that would delete history or keep less of it are not
  applied until you press *Apply These Too* when the restore is done. Other Macs' files are never read or changed.
  Turning the switch off asks first and stops the backup on a Mac you do not want backed up, such as a work laptop; the
  file stays in its folder until you delete it. There is no separate settings file: the backup is how your preferences
  move to another Mac.
- **Sync with my other devices:** a card of its own under Backup (a switch, a bold line that says deleting a clip on one device deletes it on all, a caption that says sync is not a backup (with a red icon and a note to set up a backup when sync is on and this Mac has none), and *Set Up Sync…*), off until you turn it on, and per Mac. It keeps the devices where you turn it on matching (other Macs, and Pesto on iPhone and iPad), through encrypted files in a folder in iCloud Drive, or in a folder you choose when this Mac has no iCloud Drive. If two devices edit the same clip offline, Pesto keeps the concurrent edit as a sync conflict copy so neither edit is silently lost. It is not a backup: deleting a clip, a pin or a collection on one device deletes it on all, and so does *Clear History* (pinned clips and clips in collections stay). Clearing on lock or quit and *Clear Everything* affect this Mac only. Turning it on opens one sheet that says what leaves this Mac, what does not, and what iCloud can see, with *Also sync clips with secrets* (off; those clips arrive hidden) and a count of the clips that stay here. Clips over 10 MB and a password manager's copy kept under an allowance never sync, whatever you choose. On a second device Pesto finds the sync from your other devices and shows how many clips each side has before it joins both ways; nothing is deleted by joining. A line shows the real state: *Sync is off*, *Up to date*, *Receiving from your other devices*, *Paused*, *Waiting for the Folder*, *Folder Missing*, *Nothing New Since* a time, *New key needed* after a Reset Sync on another device, or *Refused* with the reason. *Where your copies live* shows the folder, with *Show in Finder* and *Change…* (sync stops, the old folder is left as it is, and you set up in the new one). *Sync key* says whether the key is in iCloud Keychain or on this Mac, and *Show Recovery Key…* shows it again after Touch ID or your password. *Turn Off Sync* stops reading and writing without changing anything. *Reset Sync…* gives every device a new key; *Leave Sync…* stops sync here and removes this Mac's own files from the folder, and its clips stay. Both ask for Touch ID or your password. *Add a device* has *Show Pairing Code…*: a code that you scan with Pesto on an iPhone or iPad (Settings › Sync › Scan Pairing Code; the Camera app can't read it). It works once and for five minutes, holds no key, and is hidden while your screen is shared until you choose *Show Code…*. When the iPhone or iPad scans it, the sheet changes to *Allow "name" to Join?*, and one click lets it in; if a device in your sync already uses that name, *Don't Allow* is the default. If two devices scan the same code, neither joins. *Devices in This Sync* lists this Mac first, then each device whose signed details this Mac has checked: its name, its kind, when the last change from it was received and which device added it. A device whose files disappear without leaving stays listed as *No changes received since* a date, and one that used Leave Sync goes. The list is read-only: to remove a device, reset sync. A Mac that cannot get the key shows a sheet with three choices: *Show a pairing code* (scan it with Pesto on an iPhone or iPad that is already syncing, and the key arrives once that device allows it), *Compare words with another device* (eight words that the approving device must show too), and *Enter a recovery key*. If iCloud Keychain is off, a sheet says so and offers *Open System Settings* or the recovery key. The *What goes where* table under the switches has a Backup column and a Sync column: clips, pins, collections and snippets in both; hidden clips only if you choose; settings and shortcuts in the backup only.
- **Clean up copied text:** strip tracking parameters (including `utm_` and ad-click tags), normalize line endings, trim
  whitespace or collapse duplicate spaces. Each switch applies as Pesto stores the text.
- **Found on this Mac** (shown when another clipboard manager is installed): one row per app with its own *Import…*; it reads nothing until you choose that app's file and confirm. The same imports are under *Another app's library* below, for apps Pesto cannot find.
- **Import and export:** your text clips as a JSON file (the first 500 characters of each; unencrypted, secrets masked, no pictures) and back. *Import…*
  under **Another app's library** brings in clips from Paste (see [Moving from another app](moving-from.md#moving-from-paste)), Maccy, Alfred,
  CleanClip, PasteNow, CopyClip, PastePal, Pastebot, Clipy, Flycut or Unclutter, or a CSV, JSON or text file of clips from any other app (**Other File…**: you say which column is the text, when it was copied and what is pinned, or what one clip is in a text file, and the usual preview follows), or snippets from a Raycast export file (TextExpander and Alfred can convert theirs to it): single-brace placeholders such as `{date}`, `{clipboard}`, `{selection}` and `{uuid}` become Pesto's, text
  with no placeholder is pinned as a clip, and anything Pesto cannot fill in (like `{date format="yyyy"}`) is left as typed.
- **Maintenance:** rebuild the semantic search index if results feel stale.
- **Activity:** copies per day, what types you copy, your most pasted clips and which apps you copy from, for the last
  7 or 30 days.
- **Start over:** *Clear Everything* removes every clip, pinned ones too, and your collections and snippets, after Touch
  ID or your password. Your settings stay, and the welcome screen does not come back. If a backup is on, you choose
  whether to keep or delete it. If you keep it, backup waits until you resume it. If you delete it, a new one starts
  with your next copy, or when you choose *Back Up Now* if automatic backup is off. If the file could not be deleted (its folder is not available, or another Mac wrote it), Pesto says so and
  backup waits.

## About Pesto
![The About window: Pesto's version, links and copy of the diagnostics.](../images/about.png)

The version and build, the website, the release notes and the privacy page, *Pesto for iPhone and iPad* (its App Store page), *Check for Updates…* and *Show Welcome Screen*. Open it from the
menu bar or from the header of the General pane.

Esc closes the Settings window, except while a field, a sheet or the shortcut recorder is using it.
