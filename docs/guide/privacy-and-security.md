# Privacy and security

Pesto's history is sensitive by nature, so it is built to keep it on your Mac, encrypted, and out of sight of anything
that should not see it.

## What Pesto stores
Text, code, links, pictures, files and colors you copy, with the app they came from, the time, and any tags, notes or
marks you add. Text found inside pictures (OCR) is stored so pictures are searchable and so you can copy it (the first 500 characters with the clip, up to 100,000 bytes in a file of its own), encrypted like the rest, and never kept for a picture that holds a secret.

With **Strict** enabled, Pesto saves a new picture or GIF only after it passes on-device screening. It also skips
links flagged by a local check of the address. The check itself makes no request to the destination. Unknown links
can still be saved and receive a preview if Link Previews is enabled. Strict applies to this device, including
clips that arrive through sync. Previously saved flagged clips stay in history and are hidden while Strict is on.

## Where it stays
Your history lives in `~/Library/Application Support/net.copypesto.pesto/` on this Mac. **Pesto uploads nothing itself.** There is no
account, no analytics and no crash reporter. The only third-party code bundled is Sparkle, which installs updates; the
project's build files are checked by a test, and a CI check refuses an import of any of eleven well-known analytics SDKs.

The only network requests Pesto makes are:
- **Update checks** (the appcast at copypesto.net), which install only with your approval. When you accept an update, the disk image is downloaded from GitHub (github.com, the project’s release page).
- **Link previews**, when you look at a link card (title and picture of the page you copied; for a page whose address is named for a GIF, such as a Tenor or GIPHY page, Pesto reads the page once more to find its animated picture). They are on from setup on a new install (a Mac that finished setup earlier keeps them off until you turn them on), and you can turn them off in
  *Settings → Privacy*. A preview asks the linked site, which sees a request from your Mac (and the page can name an icon and a picture, which are fetched too), stopping as soon as the page header (`</head>`, or 256 KB) arrives and caching results encrypted on disk with per-host rate limits and backoff. Pesto does not fetch links that could carry a secret or trigger something (reset and verification links, links with a token, code or signature in them, signed download links, and links to shared documents such as Google Docs, Notion or Figma, where the address is the permission), search-engine results or redirect links (which get a local preview without a network request), addresses on your own Mac or network, or any link while the history is locked. Redirects are checked at every hop and refused if they lead to a private address, a search engine or a CAPTCHA page.
- **The GIF behind a picture you copied from a browser**, under the same switch (on from setup on a new install, off on a Mac that finished setup earlier). A browser can give Pesto the first frame and the picture's address. Pesto asks that address for the GIF or animated WebP so it can play and paste as a GIF. On Mac, iPhone and iPad, these requests share the link preview limits. Repeating the same copy within 10 minutes can reuse its result from memory. With link previews off or the history locked, Pesto keeps the still it received without fetching the animation.
- **Nothing for AI.** Summarize, Translate, Extract, Describe Image, picture screening and Ask Pesto run on your Mac
  with Apple Intelligence and send nothing anywhere. On iPhone and iPad, the keyboard's Ask gives Apple's on-device
  model only the question you typed in Pesto's own search field, never a clip.
- **Links you open**: Maps for an address, a carrier's tracking page, or a link inside a clip. The support buttons open GitHub forms in your browser or start an email. Pesto includes no clip content, logs or device details in these links.
- **Automatic backup**, if you switch it on: an encrypted file written to iCloud Drive or a folder you choose (see
  below). If you choose iCloud Drive, macOS uploads that encrypted file to Apple; Pesto itself sends it nowhere.
- **Sync**, if you switch it on: encrypted files written to a folder in iCloud Drive, or one you choose, and read back from your other devices
  (see below). macOS and iCloud move the files; Pesto itself makes no request and has no server.

### Sandboxed helpers on Mac
On Mac, Pesto isolates remote downloads and untrusted media decoding into two App-Sandboxed helper processes (`PestoMediaHelper.xpc` for link previews and GIF downloads, and networkless `PestoImageDecoder.xpc` for images, SVGs, and PDFs). Neither helper can read your Keychain keys, your encrypted history, or files in your home folder, and the image decoder has no network access. (The macOS App Sandbox still permits pasteboard access at the system level, and Pesto fails closed if a helper stops rather than decoding in the main app.) On iPhone and iPad, the app and all extensions already run inside the iOS App Sandbox with bounded pixel, byte, and frame limits.

## Undo
To let you undo a delete, Pesto keeps the last few deleted clips in memory, still encrypted, and never writes them to disk. Locking the history, *Clear History*, *Clear Everything* and quitting empty that list. Credentials, clips that expire on their own and clips over 4 MB are never kept for undo (a masked card or API key can be undone).

## What Accessibility is used for
Pesto asks for the Accessibility permission so that it can paste for you. It uses it in three ways:
- To press ⌘V in the app you were using, and to write the clip straight into the focused field where an app allows it.
  It checks that the app you meant is still in front before it presses anything.
- Two optional features watch keystrokes while they are on (and the small menu at the cursor, if you turn it on, watches for Escape while it is open): the append shortcut (a second ⌘C) and Paste One by One (each plain
  ⌘V pastes the next clip). Their monitors look at the key and its modifiers and ignore everything else; they do not
  record or store what you type, and they run only while the feature is on. If you choose Tab or Return in the
  *Then* menu of Paste One by One, Pesto also presses that key in the app after each clip but the last.
- Unless you paste a snippet that uses `{{selection}}`, Pesto never reads what is in a text field—it only asks where the caret or selection is, not what the field holds. When a snippet holds `{{selection}}`, Pesto reads only the active selection at paste time to fill it in and keeps nothing of it.

Without the permission, Pesto still keeps your history, and pasting from the shelf copies the clip and tells you to
press ⌘V yourself.

## Encryption
The content of everything you copy (colors aside), its preview, and the titles, notes, tags and marks you add are encrypted with AES-256-GCM before it is written to disk. The
key is random, created on first launch and kept in your login Keychain for this Mac only; it is never sent anywhere.
To notice clips that look alike, Pesto keeps a small fingerprint of each ordinary text clip's words (never a secret, a clip that
expires, or a picture) and the days it was pasted, sealed with the clip's titles and notes. It is not in a backup, it is
rebuilt after a restore, and it goes when the clip does. Finding the shared text of look-alike clips happens in memory when you
accept a suggestion. Nothing is sent anywhere, and no clip goes to the on-device model unless you click *Suggest Names*, which sees the
template with its changing words removed.
A clip's fingerprint, used to spot duplicates, is a keyed hash under that key, so it reveals nothing about the content.

What is not encrypted, so you know: the names of the apps clips came from, when they were copied and how big they are (for a picture, its width and height in pixels); what kind each clip is (text, picture, link and so on), whether it is pinned, how often it was pasted and which collection it is in; which clips are secrets, their category and the masked preview the shelf shows (for a card its last four digits; for a key with a known prefix, such as `ghp_`, that prefix and how many characters it hides; for a JWT, a long random key or a password hash, how many characters it hides; other secrets show only dots or a label); its length in characters, the language of a code clip, its expiry and shortcut, and whether it is marked sensitive, flagged adult or came from another device (with the device's identifier and the number that orders it among that device's clips); the names, icons and rules of your collections; colors you copied; and a coarse fingerprint of each picture, used to spot near duplicates.
While the history lock is off, the preview of your latest clip that holds no secret is also kept in a small file only
your user account can read, so the `pesto` command and AppleScript can show it; turning the lock on removes it. If Pesto crashes, a short diagnostic line (up to 160 characters, never clip content) may be written to `last-exception.txt`, and Quick Look or dragging a clip out of the shelf writes a temporary file that is removed after use. Pesto
puts nothing into Spotlight: a version that offered it left an index, and the first launch of this one removes it.
When you add the Recent Clips desktop widget on macOS, Pesto keeps a small
encrypted copy of your newest clips that are not secrets (short previews, small pictures, short texts whole, and the
color and icon of the app each came from), and of
your first 24 collections (their names, icons and colors, and up to eight such clips each, never their rules) so a
widget can be set to one, in its app group folder, with a key in your keychain that only Pesto and its widget can read;
with the history lock on it holds none, and removing the widget removes it.

On iPhone and iPad your history is encrypted the same way, under a key in that device's Keychain that never leaves it.
Pesto's extensions never open your history or hold its key. Each gets only a small encrypted file:
- **The Share sheet** encrypts what you share for the Pesto app alone, and Pesto takes it in when it next opens. It uses quantum-resistant hybrid key exchange (X-Wing) on iOS and iPadOS 26 or later, and X25519 on iOS and iPadOS 18. To let you pick a collection while sharing, Pesto also keeps a tiny encrypted list of your unlocked manual collection names and icons (never any clips or locked collections) under a Share-only Keychain key; History Lock and Clear History wipe it.
- **Widgets** keep the same encrypted snapshot on iPhone and iPad (your newest and pinned clips that are not secrets, as short previews and small pictures, under a key only Pesto and its widget hold) whenever Widgets are enabled in Pesto's Settings (even before you add the first widget, so a newly placed widget shows your clips immediately); Clear History empties it, and turning Widgets off removes both the file and its key.
- **AutoFill and the keyboard** share one file of pinned clips, snippets and recent text, with the color and icon of the
  app each came from; small thumbnails of pictures, and, while you use Pesto's keyboard, up to 24 pictures (24 MB in all) at full size, and up to 8 GIFs, sit beside it as encrypted files of their own. Only Pesto, its AutoFill and its keyboard hold its key. The file exists only while AutoFill or the
  keyboard is on, and never holds a secret, a clip still being checked, a flagged clip or one that expires.
- **What the keyboard saved** waits in a file of its own until Pesto takes it in (see [What is never
  captured](#what-is-never-captured)).

While the history lock is on, the widgets and the keyboard show no clips unless you turn on *Allow in Widgets and
Keyboard while locked*.
The title of a page behind a link is encrypted along with your own titles, notes and tags, and so are the numeric
vectors used for search by meaning (they describe a clip's topic and can hint at its words).

Backups are encrypted the same way before they are saved anywhere: with a passphrase you choose, or with a random
recovery key alone (a backup is never left unencrypted, and there is no empty passphrase). If you switch on automatic
backup (off by default, per Mac), the file goes to iCloud Drive or a folder you picked, and whatever syncs that folder
sees only encrypted bytes. Pesto has no server of its own that receives it. The recovery key is kept in this Mac's
Keychain so it can be shown again, only after Touch ID or your password.

On iPhone and iPad a backup is made only when you tap *Back Up Now…* (Settings → Data → Backup). It is the same
encrypted file, written to a temporary folder that is emptied when Pesto locks or closes, and saved only where you choose
in Files. Its recovery key is kept in that device's Keychain, never synced, and shown again only after Face ID, Touch ID
or the passcode. Clips with secrets stay out unless you include them. *Restore from Backup…* opens a backup from this
device or from a Mac; a Mac's settings in it are not applied.

A backup keeps whether a clip is hidden, not the choices you made on that device. A clip you marked Sensitive comes
back covered only if the content filter covers it. What Pesto learned from your choices is not in the file either.

Sync (off by default, per Mac) works the same way: each Mac writes its own encrypted files into a folder in iCloud Drive, or one you choose, and reads the others'. In iCloud Drive, Apple sees file names, sizes and when they change, never your clips. Each file is sealed with AES-256-GCM under a sync key that is separate from the key that protects your history here; the history key never leaves this Mac. The sync key lives in iCloud Keychain when the app carries Apple's entitlement for it, and otherwise in this Mac's Keychain, joined by a recovery key, by approval from another Mac that shows the same eight words, or by a pairing code scanned inside Pesto on an iPhone or iPad. The code holds no key: it carries a one-time secret that only proves which two devices met, lives in memory for five minutes, and works once. The key still moves sealed to the joining device's own key. On macOS 26 and iOS and iPadOS 26 or later, pairing uses quantum-resistant hybrid key exchange (X-Wing: ML-KEM-768 + X25519). Sync files on those versions also carry hybrid Ed25519 + ML-DSA-65 signatures with downgrade protection. Devices on macOS 15 or iOS and iPadOS 18 stay compatible using X25519 and Ed25519. Files are signed, chained and checked, so a changed, replayed, downgraded or cut-off file is refused and shown as such. Once every device runs macOS 26 or iOS and iPadOS 26 or later, choosing *Reset Sync* replaces the sync key so no earlier X25519 grant protects the new key. Clips that hold secrets are not sent unless you choose *Also sync clips with secrets*; a clip that syncs that way arrives hidden on the other device, including one you hid with *Treat as Secret*. Choose
*Not a Secret* for such a clip, and a later change from another device leaves it shown, unless it holds a card number
or a key. What Pesto learned from your choices never syncs. A copy kept from a password manager under an allowance, and any clip over 10 MB, are never sent. Your settings, shortcuts and ignored apps never sync. *Reset Sync* replaces the key on every Mac; *Leave Sync* removes this Mac's own files from the folder.

What that protects: someone who copies your database file or your disk. What it does not protect: someone who is
logged in to your unlocked Mac as you, because your Mac can decrypt the history for you. If you lose the Keychain item
(for example by erasing the Mac), the old history cannot be recovered. Pesto then offers to start with an empty history
rather than silently creating a new key.

## What is never captured
- Anything a password manager marks as concealed or transient (the standard clipboard markers).
- Copies made in apps on the exclusion list: 1Password, Bitwarden, Dashlane, LastPass, Keeper, KeePass-style apps,
  Apple Passwords and Keychain Access, among others. The built-in apps that are installed on this Mac are shown in *Settings → Privacy → App exclusions*, with a count of the rest;
  add your own apps there too, and remove them any time. The built-in list cannot be shortened, but you can allow one
  app for 15 minutes, an hour, four hours or until Pesto quits, as you choose (after Touch ID or your password, unless you confirmed it recently). What
  it marks as concealed meanwhile is kept hidden as a "Credential" and removed when the allowance ends (a day at the latest; pin a clip to keep it).
- A copy made in an excluded app is dropped even after you switch away from it, so a password copied and then
  pasted elsewhere does not slip in.
- On iPhone and iPad, the Pesto keyboard saves a copy made while it is open only when *Save automatically* is on in Pesto's
  *Keyboard & AutoFill* settings, and never one marked concealed or transient. Before it reads anything, it checks only
  that the clipboard changed and what kinds of content it holds. What it saves is encrypted for the Pesto app alone
  and waits for Pesto to open; the keyboard cannot read your history. Until then the keyboard shows what it saved, from
  an encrypted file of its own that never holds a secret text and is removed when you clear your history, lock it or
  turn the keyboard off. *Keep copies from other devices* controls whether the keyboard and Pesto keep copies
  received from your Mac or another device through Apple's Universal Clipboard. The switch is under *Other
  Devices* in Pesto's settings, beside Sync, on unless you turn it off. Pesto Sync receives clips from your synced
  devices either way.

## Secrets
![Hidden clips on the shelf: a card number, two API keys, and a password.](../images/sensitive-card.png)

Credit card numbers, API keys, tokens and similar are detected and **masked** on the cards. To read one, click the eye
on the card (or right-click it and choose *Show*): after Touch ID or your password (asked inside the shelf, and not again
for 1, 5, 15 or 60 minutes, as you choose in Settings → Privacy) the text shows until you choose *Hide*, close the shelf, lock the history or cover the clips. Pasting a
clip always pastes the real text.

A **picture** gets the same cover when the text Pesto reads in it holds a secret, such as a photo of a card or a
screenshot of a key. The card shows a lock, a *Picture* label, the dots and a badge such as *Card*, and no thumbnail is
drawn. *Show* asks for Touch ID or your password like a text does, then draws the picture in place until you choose
*Hide*. A picture also stays covered while Pesto is still reading its text, even with the content filter set to Show, so a
photo of a card is never drawn first.

**Your own call.** Right-click a text, code, or picture clip (or open **More** in Clip Details on iPhone and iPad) and
choose **Privacy ▸ Treat as Secret** to hide one Pesto missed: its preview becomes dots, and any cached thumbnail or
recognized text is cleared. **Not a Secret** shows a clip Pesto masked by mistake, such as a build number read as a key,
after Touch ID, Face ID, or your password. Heuristic matches (`password:` lines, `name = secret` lines, long random
strings) unmask directly and can be remembered locally. Card numbers, keys with a known prefix, tokens, ID numbers, and
password hashes ask for an explicit warning confirmation and fresh authentication, unmask only that clip and its exact
copies on this device, and never relax detection for future copies. Temporary password-manager copies always stay hidden,
and Pesto says so. Both actions apply to matching clips, and **⌘Z** takes either back.

**A password has no type of its own.** Pesto does not sort clips into a Password kind, and it is not a password
manager. Choose **Treat as Secret** for a password you copied: its preview becomes dots, the real text shows only after
Touch ID or your password, and a paste still writes it. A password manager's own copies are hidden for you already.

**Cover anything.** **Privacy ▸ Mark as Sensitive** works on every clip, on the Mac and on iPhone and iPad, and the
cover stays on whatever the content filter is set to: you chose it. It is a blur, so *Show* needs no Touch ID, unlike a
secret. **Privacy ▸ Always Cover Clips from** *the app* covers every later copy from that app the same way, and Pesto
still keeps the copy. Pesto never guesses an app: only that command, or *Add Rule…* in Settings, sets one. **⌘Z** takes
the command back.

Pesto remembers **Treat as Secret**, heuristic **Not a Secret** choices, and **Mark as Sensitive** on a link on this Mac
only: copy the same text again and it is hidden or shown the same way (confirmed hard-match overrides apply only to that
clip; future copies stay hidden); copy another link from a site you covered and it is covered too. A site you showed is
no longer flagged by its address or page title, but its pictures are still screened. What it learned is
encrypted with your history, never synced or backed up, and never stops Pesto from keeping a copy. *Settings → Privacy →
Learned from your choices* lists it (a site or an app by its name; a text as "A copied text", with the app and the
date), and lets you forget one item or everything, or stop learning. *Show* on a text lets you see what it is about
after Touch ID or your password: Pesto looks the text up in your history, up to 500 characters, and shows it until you
choose *Hide* or leave the pane. The rule never holds the text, so once the clip is gone it says "Not in your history
now." *Add Rule…* adds a site or an app by hand; adding a site rule immediately covers matching links (and pending browser GIF stills) already in your history as well as future copies. *Clear Everything* forgets it too. To keep Pesto from
saving anything copied in an app, use *App exclusions* instead.

**Decode JWT.** A masked JWT (a login token) also has *Decode JWT* in its menu, under *Show*. It asks for Touch ID or your password the same way, then opens a popover on the card with the token's header and payload as readable JSON, its issue and expiry times as dates and whether it has expired. It never shows the signature and never checks it: the popover says *Not verified*. *Copy Payload* (or Return) copies the payload as a concealed copy, and Escape, hiding, closing the shelf, locking the history or covering the clips closes it. Nothing decoded is stored or sent anywhere, and the AI never sees it.

## Locking your history
![The shelf blurred behind a "History locked" panel with an Unlock with Touch ID button.](../images/history-locked.png)

*Settings → Privacy → History lock* shows a lock screen over a blurred shelf with the Touch ID prompt inside it (or use
your password). The history locks a set time after you last unlocked it. While it is locked, the shelf, the `pesto://`
links, AppleScript, Shortcuts and the Control Center button cannot read or paste your clips, nothing in it can be
edited or deleted, and turning on sync, adding a device or changing how long clips are kept asks you to unlock first.
New copies are still saved, and sync waits until you unlock. With the
lock on, turning it off, exporting and importing history ask for Touch ID or your password. Pasting a clip that
contains a secret keeps it off Universal Clipboard and away from other clipboard managers that respect the mark, and removes it from the
clipboard after 30 seconds unless you copied something else by then. History can also be cleared
when you quit or when the screen locks (*Settings → Data*). Decrypted previews are removed from memory when the
history locks.

The lock stops someone at your unattended Mac. It does not stop another program running as you: those programs can read
your files. Pesto encrypts what it stores, but a process running as you on an unlocked Mac is not a threat model any
app can fully defend against.

### Locking one collection
Right-click a collection chip (on iPhone and iPad, touch and hold it) and choose **Lock Collection** to put that
collection behind Touch ID, Face ID or your password while the rest of your history stays at hand. Its clips then show
only on its own chip, after you choose **Unlock**, and never in *All*, Pinned, a search across everything or a smart
collection. They never leave Pesto: widgets, the keyboard, AutoFill, Shortcuts, AppleScript and the `pesto` tool do
not see them. What you opened closes again when the shelf closes or Pesto leaves the screen, when the History Lock
locks and when the screen sleeps. Locking needs nothing; unlocking, deleting and exporting a locked collection ask
first. The lock belongs to the device: a collection locked on your Mac is not locked on your iPhone until you lock it
there too. Smart collections cannot be locked, because they are rules over your whole history.

## Screen sharing and sensitive content (the blur)
Hide during screen sharing is off until you turn it on (*Settings → Privacy*). With it on, clips are blurred while your screen is being shared or mirrored, or while a known sharing app is open. macOS gives apps no way to see that a share is under way, so Pesto watches for a mirrored display, for sharing or recording apps such as Zoom, Teams, FaceTime and OBS, and for the "sharing your screen" bar that Chrome, Firefox, Edge, Brave and Arc show while a page shares your screen or a window; a share of one tab, and shares from Safari, are not seen. For those, choose **Hide Clip Contents** in the menu bar before you share (and **Show Clip Contents** afterward; a single covered clip also has its own **Show**, in the clip's menu or on the cover), or use the *Hide Clip Contents* action in Shortcuts, where it can have a keyboard shortcut, or as a Focus filter. You can hide a browser's bar while you still share, so once Pesto has seen it, clips stay covered until that browser quits or you say the share ended: choose **Show Clip Contents** on the covered shelf or in the menu bar. The next share covers them again. For an app that is only open, or a mirrored display, that lasts until the shelf closes, at most five minutes, because Pesto cannot tell when the next share starts. The shortcut, the Shortcuts action and a Focus filter never lift the cover of a share. Links to adult sites are detected on your Mac by their address, and by their page title when link previews are on. Pictures, and the pictures on linked pages, are screened by your Mac's on-device model when Apple Intelligence is on (macOS 27): its safety guardrails refusing a picture is the signal, so it is best-effort and can miss things. Nothing is stored or sent anywhere by this. Matches are blurred, hidden or shown as you choose (*Settings → Privacy*); right-click any clip and choose **Mark as Sensitive** to blur one yourself. A covered clip shows only its **⌘** number (clips 1 to 9), its kind as one word (a hidden secret reads *Text*), how long ago you copied it, and the color mark you gave it (yours, so you can tell covered clips apart); never the app it came from, a title, a file name, a link's address, a size, a color or what kind of secret it is, and VoiceOver says no more than that. A clip the sensitive-content filter blurs, and a hidden secret, also show the title you gave them above the lock, because a name you chose is not the secret; so name a secret something that does not give it away. The screen-share cover and Hide Clip Contents show no title anywhere. Return, **⌘1** to **⌘9** and a double click paste a blurred clip without showing it; choose **Show** to look at it. After you reveal a blurred clip, its *Privacy* menu offers **Hide Again** or **Mark as Not Sensitive**.

On iPhone and iPad, iOS controls whether Lock Screen widgets reveal clip previews while locked. Open
**Face ID & Passcode** in iOS Settings and look under **Allow Access When Locked** to manage that access. When iOS hides the preview, the widget offers
no clip-specific action.

## Exports

On iPhone and iPad, *Settings → Data → Export History (JSON)…* asks for Face ID, Touch ID, or your passcode each
time when the History Lock is on. Bulk JSON exports leave out clips in collections locked on this device.

*Settings → Data → Import and export → Text history → Export…* writes a plain, **unencrypted** JSON file of your text, code, link and color clips: the first 500 characters of each, the app it came from, the time, and any title, note, tags and pin you added. Clips containing secrets are masked in it. Pictures and files are left out (a picture's text and a file's path would otherwise be in it), but keep the file as private as you would the text it holds. On Mac, choose the destination before Pesto checks the History Lock and writes the file.

*Export Collection…* writes a compact compressed `.pesto` file (**unencrypted**) with the whole text of each clip and its pictures, up to 4 MB a clip (and Pesto still opens earlier JSON `.pesto` and `.json` collection files). A clip with a secret, a hidden copy from a password manager, a file clip (its path would name your folders) and a clip over the limit are left out, never masked into the file, and the alert after saving says how many. It also carries each clip's source app and the time it was copied, and your titles, notes and tags. The file is for whoever you give it to, so share it as you would the clips themselves. Opening a `.pesto` file asks before importing, and asks for Touch ID or your password first when the History Lock is on.

## The Privacy pane
*Settings → Privacy* opens with what stays on this Mac, shows how many copies Pesto has refused (excluded apps, concealed sources and other devices; counts only, never what was copied) and lets you turn link previews off.

To speak from your own numbers ("Pesto skipped 5 copies from your other devices in the past two weeks"), Pesto also keeps a few counts per day for the past two weeks: copies from other devices it skipped, and whether you opened the shelf from the menu bar or with its shortcut. They are counts only, never what was copied, which app, or when in the day. They stay on this device, are never synced, exported or backed up, and are erased by Clear History, Clear Everything, Reset Suggestions and a restore.

**Clear Everything** is in *Settings → Data → Start over*: it removes every clip, pinned ones too, and your collections and snippets, after authenticating.

## Deleting
- *Clear History* (menu bar) removes the last 5 minutes, the last hour, today, or everything except pinned clips and
  clips in collections, after asking you to confirm. With sync on, it clears them on your synced devices too.
  A backup made before the clear can bring them back, until newer automatic backups have replaced it. Update Pesto on
  every synced device: an older version also deletes a cleared clip that you pinned there.
  Use *Clear Everything* in *Settings → Data → Start over* to remove
  pinned clips and collections too.
- Recent searches are sealed on disk under the history key, skipped for secrets and widget links, and cleared by *Clear
  History* and *Clear Everything*.
- Deleting a clip removes its previews, its search entry and its file copies, not just the row.
- **What Clear Everything guarantees, and what it does not.** Deleting a row does not overwrite the part of the database
  file it sat in; the bytes stay there, and in the file's write-ahead log, until something else is written over them (we
  measured this on macOS 27: the encrypted text of deleted clips was still in the files after a clear). So after it has
  removed everything, Pesto replaces its encryption key with a new random one. What was encrypted under the old key can
  no longer be opened by anyone, including you. What it cannot reach is anything that was never encrypted: the names of
  the apps clips came from, their times, sizes and kinds, collection names, the masked previews of secrets and color
  values stay in those freed pages until they are reused. A backup file has its own key and is not touched (Clear
  Everything pauses or removes it as you chose). An old copy of your login Keychain in a Time Machine backup or an APFS
  snapshot still holds the old key, and so can a Keychain item made by a copy of Pesto with another signature, which macOS
  opens only with your password and may not let Pesto change. If the key cannot be replaced, the clips are still removed and the old key stays.
- Pesto never puts clips into Spotlight.

## Reporting a problem
Found a security or privacy problem? Please report it privately rather than in a public issue: email
security@copypesto.net, or see copypesto.net/security.
