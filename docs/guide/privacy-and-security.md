[← Pesto user guide](README.md)

# Privacy and security

Clipboard history is sensitive by nature. Pesto keeps your history encrypted on your device, runs AI locally and avoids third-party servers.

## What Pesto stores
Pesto stores text, code, links, pictures, file paths and colors you copy, along with source app, timestamp, titles, notes, tags and colors. Recognized text inside pictures (OCR) is stored encrypted so pictures are searchable (first 500 characters) and copyable (up to 100,000 bytes in a sealed file), and is never saved for a picture containing a secret.

With **Strict** enabled under *Explicit pictures and links*, Pesto saves a new picture or GIF only after it passes on-device screening and skips links flagged by a local URL check (no request is sent to the link). Unknown links still save and can fetch previews if Link previews is on. Strict applies per device (including synced clips) and hides previously saved flagged clips.

## Where it stays and network requests
Your Mac history lives in `~/Library/Application Support/net.copypesto.pesto/`. **Pesto uploads nothing itself.** There is no account, no analytics and no crash reporter. The only third-party library bundled on Mac is **Sparkle** for updates; automated CI tests reject any import of eleven well-known analytics SDKs.

The only network requests Pesto can make are:
- **Update checks:** checks the Sparkle appcast at `copypesto.net` and downloads updates from GitHub Releases (`github.com`) only after you accept.
- **Link previews** (on for new installs; switchable in *Settings → Privacy*): fetches a link's page title, icon and image (stopping at `</head>` or 256 KB, cached encrypted on disk with per-host rate limits and backoff; GIF pages such as Tenor/GIPHY make one extra fetch for the animation). Pesto refuses private/local network addresses, reset/token/signed/shared-doc URLs (Google Docs, Notion, Figma), search-engine result/redirect URLs (local preview only), any redirect hop to a private address, search engine or CAPTCHA page, and all links while History Lock is active.
- **Browser GIF fetches** (under the same Link previews switch): fetches the animated GIF/WebP behind a browser's copied still image using the same bounds and a 10-minute in-memory dedupe cache. Disabled when Link previews is off or History Lock is on.
- **Links you open:** Maps, carrier tracking pages, links inside clips, or Settings support links (GitHub forms or blank email; Pesto never attaches clips, logs or device info).
- **Backup & Sync (optional, off by default):** Pesto writes encrypted files to a folder you pick; if you pick iCloud Drive, macOS/iOS syncs those encrypted bytes to Apple.
- **Zero network AI:** Summarize, Translate, Extract, Describe Image, picture screening and Ask Pesto run entirely on-device with **Apple Intelligence**. On iOS, the keyboard's Ask sends only the question typed in Pesto's search field to the on-device model, never clip contents.

### Sandboxed helpers on Mac
On Mac, network fetches and untrusted media decoding run in two App-Sandboxed XPC helpers: `PestoMediaHelper.xpc` (link previews and GIF downloads) and networkless `PestoImageDecoder.xpc` (images, SVGs and PDFs). Neither helper can read your Keychain, encrypted history or home folder. If a helper stops, Pesto fails closed rather than decoding in the main app. On iPhone and iPad, the app and every extension run inside the iOS App Sandbox with strict pixel, byte and frame caps.

## Undo
Deleted clips wait in memory, still encrypted, and never touch disk. Locking history, *Clear History*, *Clear Everything* and quitting empty the undo buffer. Temporary credentials, expiring clips and clips over 4 MB are never kept for undo (a masked card or API key can be undone).

## What Accessibility is used for
macOS Accessibility is used for three things only:
1. Sending **⌘V** (or writing into the focused field) only after verifying the intended target app is still frontmost.
2. Temporary key monitors while optional features are active: double-⌘C append, *Paste One by One* (and its optional *Then: Tab/Return* keystroke), and Escape dismissal on the cursor menu. Monitors inspect only keycodes/modifiers and never record typing.
3. Reading the active selection solely at paste time when a snippet contains `{{selection}}` (nothing is kept); otherwise Pesto asks only for caret bounds, never field text.

Without Accessibility, Pesto still records history and copies selected clips so you can press **⌘V** yourself.

## Encryption

### What is encrypted
Every clip payload, its preview (including color values and masked secret previews), titles, notes, tags, link page titles, semantic search vectors, text-similarity fingerprints and paste-day counts are encrypted with **AES-256-GCM** before touching disk. Each Mac or iOS device generates a random per-install key in its local **Keychain** (never synced). Duplicate-detection hashes are keyed under that key so they reveal nothing about content. Similarity grouping happens in memory only; *Suggest Names* sends only the anonymized template (changing words removed) to the on-device model.

### What stays unencrypted
For transparency, the database keeps these non-content metadata columns unencrypted: the names of the apps clips came from, when they were copied and how big they are (and pixel dimensions for pictures); what kind each clip is, whether it is pinned, how often it was pasted and which collection it is in; which clips are secrets and their category (masked previews and color values stay encrypted); character count, code language, expiry, shortcut, sensitive/adult/remote flags (with remote device ID and sequence number); the names, icons and rules of your collections; and a coarse fingerprint of each picture for near-duplicate checks.

Other local exceptions:
- While History Lock is off and clips are not hidden, a small owner-only file keeps the preview of your latest clip that holds no secret, which only your user account can read, for the `pesto` CLI and AppleScript. Locking or choosing **Hide Clip Contents** deletes it.
- Crash diagnostics write a short owner-only note to `last-exception.txt` (never sent, deleted by *Clear Everything*), keeping the first line of the error (at most 160 characters), which can quote a stored value.
- Quick Look, Copy/Paste as File and Share create short-lived temporary files removed after use. Dragging an image to Finder writes straight to the destination via a file promise (zero temporary copies); unrevealed secrets, credentials, covered clips and locked-collection clips cannot be dragged out to other apps, and revealed secrets transfer in memory with no file. Enable *Strip photo metadata when dragging out* in *Settings → Privacy* (off by default) to remove GPS, camera and date metadata from photos dragged to other apps.
- Pesto never indexes clips in Spotlight (and cleans up legacy indexes from earlier builds).

### Mac desktop widget and iOS extensions
Extensions never open your history database or hold your history key. Each uses a narrow, separately keyed encrypted snapshot in the app group:
- **Recent Clips widget (Mac signed widget builds & iOS):** encrypted snapshot of up to 8 newest and 6 pinned eligible clips plus your first 24 collections (names, icons, colors and up to 8 clips each, with no rules, secrets, adult, pending or expiring clips), under a widget-only Keychain key. Kept current while Widgets are enabled on iOS (and while a widget is installed on Mac); cleared on *Clear History* and wiped with its key when turned off.
- **iOS Share sheet:** seals shared items to Pesto's app-only inbox key using quantum-resistant X-Wing HPKE on iOS/iPadOS 26+ (X25519 on iOS 18). Collection picking reads a tiny encrypted list of unlocked manual collection names/icons (zero clips, zero locked collections) under a Share-only key wiped on Lock or Clear.
- **iOS AutoFill & Keyboard:** shares one encrypted quick-insert set (pinned, snippet and recent non-secret text/OCR plus app icons, sidecar thumbnails, up to 24 EXIF-stripped photos / 24 MB and up to 8 GIFs / 24 MB) under an AutoFill+Keyboard-only key. Clips saved while the keyboard is open wait in a separate encrypted additions file (never holding secrets) until Pesto ingests them; wiped on Lock, Clear or turning the keyboard off.
- While History Lock is on, iOS widgets and the keyboard hide clips unless *Allow in Widgets and Keyboard while locked* is enabled.

### Backups and sync
- **Backups:** always AES-256-GCM encrypted under a passphrase or random recovery key (never unencrypted). Recovery keys live in the device Keychain and display only after authentication. On iOS, *Back Up Now…* writes only on demand to a temporary folder emptied on lock/close until saved in Files. Backups preserve hidden flags but never device-local learned rules.
- **Sync:** each device writes encrypted, signed, chained files to a shared folder under a separate sync key (your history key never leaves the device). In iCloud Drive, Apple sees file names, sizes and timestamps, never clip content. Signed builds share the sync key via iCloud Keychain; other builds use the recovery key, eight-word approval, or a 5-minute single-use pairing QR code (carries no key). On macOS 26 / iOS 26+, pairing uses quantum-resistant X-Wing (ML-KEM-768 + X25519) and sync files carry hybrid Ed25519 + ML-DSA-65 signatures with downgrade protection (staying compatible with macOS 15 / iOS 18 via X25519/Ed25519; *Reset Sync* rotates to fresh post-quantum grants once all devices upgrade). Tampered, replayed or truncated files are refused. Secrets stay local unless *Also sync clips with secrets* is enabled (arriving hidden). Learned rules, temporary password-manager allowances, settings, shortcuts, exclusions and any clip over 10 MB, are never sent.

### Threat model
Encryption protects against someone copying your database or disk offline. It cannot stop another process running as your own user account on an unlocked Mac, because that user can read Keychain items and preferences. If you lose your Keychain key, Pesto refuses to overwrite history silently and lets you quit, restore a backup or start fresh.

## What is never captured
- Copies marked concealed or transient by password managers or apps.
- Copies from excluded apps (1Password, Bitwarden, Dashlane, LastPass, Keeper, KeePass apps, Apple Passwords, Keychain Access, plus any apps you add — including background copies declaring `org.nspasteboard.source` for an excluded app), even if you switch apps before pasting. Built-in exclusions are append-only; *Allow…* temporarily captures from one password manager for 15 minutes, an hour, four hours or until Pesto quits (authenticated), storing every copy made during that allowance hidden as *Credential* until it expires (24 hours max; pin to keep). When a non-concealed copy (such as a `⌃⇧⌘4` screenshot) is skipped while an excluded app is in front, Pesto shows a quiet notice in the shelf and menu bar with an explicit **Keep This Clip** action (never shown for concealed copies, hidden when locked or covered, and never automatic).
- On iOS, the Pesto keyboard captures copies only when *Save automatically* is enabled, inspects pasteboard change counts/types before reading, drops concealed/transient copies, and seals saved items to Pesto's inbox. Universal Clipboard copies follow *Keep copies from other devices* (on by default).

## Secrets
![Hidden clips on the shelf: a card number, two API keys, and a password.](../images/sensitive-card.png)

Credit cards, API keys, JWTs, two-factor setup QR codes (`otpauth://`) and similar secrets are automatically **masked** on cards, including photos whose OCR text or QR codes contain a secret (pictures stay covered while analysis runs so cards never flash). Click the eye button or choose **Show** (authenticated via Touch ID/password inside the shelf, remembered for 1, 5, 15 or 60 minutes) to reveal until you hide, close, lock or cover. Pasting always writes the real value, keeps it off Universal Clipboard, and clears it from the clipboard after 30 seconds (two minutes on iOS).

- **Your own call:** choose **Privacy ▸ Treat as Secret** on any text, code or picture clip to mask it and purge cached previews/OCR. **Not a Secret** unmasks false positives after authentication: heuristic matches (`password:`, `name = secret`, high-entropy strings) unmask and can be remembered locally; hard matches (cards, prefixed keys, JWTs, IDs, hashes) require explicit warning confirmation and fresh authentication, unmask only that exact clip locally, and never relax future detection. Temporary password-manager copies cannot be unmasked. **⌘Z** undoes either choice.
- **Cover anything:** **Privacy ▸ Mark as Sensitive** blurs any clip regardless of content-filter mode (no Touch ID needed to reveal). **Privacy ▸ Always Cover Clips from** an app covers future copies from that app without dropping them.
- **Learned choices:** stored locally, sealed under your history key, never synced or backed up, and manageable in *Settings → Privacy → Learned from your choices* (*Show* reads up to 500 characters from live history after authentication; *Add Rule…* covers matching history links immediately; *Clear Everything* wipes learned rules).
- **Decode JWT:** masked JWTs offer top-level *Decode JWT* in the Open group (authenticated) to inspect header, payload and expiry locally (*Not verified*; *Copy Payload* copies concealed; never stored or sent to AI).

## Locking your history
![The shelf blurred behind a "History locked" panel with an Unlock with Touch ID button.](../images/history-locked.png)

*Settings → Privacy → History lock* locks the shelf behind Touch ID or your password after your chosen window. While locked, the shelf, `pesto://` links, AppleScript, Shortcuts and Control Center cannot read, edit, delete or paste clips; decrypted previews purge from memory; new copies still save encrypted and sync pauses until unlock. Disabling the lock, exporting or importing requires authentication. History can also auto-clear on screen lock or quit (*Settings → Data*).

### Locking one collection
Right-click (or touch and hold on iOS) any manual collection chip and choose **Lock Collection** to require biometric/password unlock for that collection alone while the rest of Pesto stays open. Locked-collection clips never appear in *All*, *Pinned*, global search, smart collections, widgets, keyboard, AutoFill, Shortcuts, AppleScript, CLI or bulk JSON exports, and relock when Pesto closes or sleeps. Collection locks are per-device; smart collections cannot be locked.

## Screen sharing and sensitive content
Enable *Hide contents during screen sharing* (*Settings → Privacy*) to blur cards automatically when a display is mirrored, a sharing/recording app (Zoom, Teams, FaceTime, OBS) is running, or Chrome/Firefox/Edge/Brave/Arc displays a sharing bar. For Safari or single-tab shares, use **Hide Clip Contents** in the menu bar, Shortcuts, a global hotkey or a Focus filter. Browser-share covers persist until the browser quits or you click *Show Clip Contents*; app/mirror overrides last until the shelf closes (max five minutes).

Adult links are checked locally by URL and page title; pictures are screened on-device via Apple Intelligence on macOS 27 / iOS 27 (best-effort). Covered cards show only **⌘** position (1–9), one-word kind, age and user color mark. They never show source app, link host, file name, size, color hex or secret type (custom titles show above secret/sensitive covers, never on screen-share covers). Blurred clips still paste directly with **Return**, **⌘1**–**⌘9** or double-click.

On iOS, Lock Screen widget previews follow *Settings app → Face ID & Passcode → Allow Access When Locked*.

## Exports
- **Export History (JSON):** writes an **unencrypted** JSON file of text, code, link and color clips (first 500 characters, omitting secrets, pictures, files and locked collections). Requires authentication when History Lock is on.
- **Export Collection (`.pesto`):** writes a compressed **unencrypted** file with full text and pictures up to 4 MB per clip (up to 1,000 clips), excluding secrets, password-manager copies, clips still being checked, sensitive or explicit clips, and file clips with a count. Opening a `.pesto` file always prompts (and authenticates if locked).

## Local counts and deleting
- **Local telemetry-free counts:** *Settings → Privacy* shows skipped-copy counts, and Pesto keeps 14-day local-only daily counts (skipped remote copies, menu-bar vs hotkey opens) solely for *Review Your Setup* tips. These never record content, app names or times, and are erased on *Clear History*, *Clear Everything*, *Reset Suggestions* or restore.
- **Clear History** deletes unpinned clips outside collections (syncing across devices when sync is on). **Clear Everything** (*Settings → Data → Start over*) deletes all clips, pins, collections, snippets and sealed search history after authentication.
- **Key rotation on Clear Everything:** because SQLite freed pages and WAL files can retain old ciphertext bytes until overwritten, *Clear Everything* generates a fresh random Keychain key so old encrypted bytes become permanently unreadable. Unencrypted metadata in freed pages overwrites over time, backup files keep their own keys, and old Time Machine/APFS snapshots or differently-signed Keychain items are outside Pesto's reach.

## Reporting a problem
Report security or privacy issues privately via `security@copypesto.net` or `copypesto.net/security`.

---

[← Automation](automation.md) · [User guide](README.md) · [FAQ →](faq.md)
