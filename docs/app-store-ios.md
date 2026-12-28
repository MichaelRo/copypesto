# The iPhone and iPad app on the App Store

This is the source for the English listing on App Store Connect. The [iPhone and iPad app](https://apps.apple.com/app/id6836985597)
is available on the App Store. Get the native Mac app from [copypesto.net/download](https://copypesto.net/download/).
Signing and the developer portal are in [ios-signing.md](ios-signing.md).

## Release setup

- [x] An App Store Connect record for `net.copypesto.pesto`, platform iOS (the bundle ID is the Mac
      app's on purpose, ADR 0020, so the sync key can arrive through iCloud Keychain).
- [x] A distribution certificate and an App Store profile for the app and its four extensions
      (`.share`, `.autofill`, `.widget`, `.keyboard`), each with the app group `group.net.copypesto.pesto` and the Keychain groups
      in [ios-signing.md](ios-signing.md).
- [x] A privacy policy URL (`https://copypesto.net/privacy/`, including `#ios` "On iPhone and iPad"). App Store Connect requires one even for an app that collects nothing.
- [x] The export compliance answer, confirmed by the maintainer (`ITSAppUsesNonExemptEncryption = NO` in `Pesto.yml`).
- [x] The iPhone and iPad listing is live with screenshots. Review them for each new version as described below.
- [x] A privacy manifest in every bundle and a Face ID purpose string (`MobileSubmissionTests`).

## Listing

| Field | Value |
|---|---|
| Name | Pesto: Clipboard Manager |
| Subtitle (30) | Encrypted History & Mac Sync |
| Category | Productivity (secondary: Utilities) |
| Price | Free. Every feature, no in-app purchase (ADR 0001) |
| Age rating | 4+ (no web browser, no user-to-user content, nothing from a server) |
| Support URL | `https://copypesto.net/docs/` |
| Marketing URL | `https://copypesto.net/iphone-and-ipad/` |

**Promotional text (170):** Save clips on iPhone and iPad. Find text, even inside pictures, and paste clips with AutoFill or the optional keyboard. Encrypted on your device.

**Description:**

> Save a link, a piece of text, or a picture now and find it when you need it again. Pesto keeps saved clip content encrypted on your iPhone or iPad.
>
> Save clips with Paste, the Share sheet, drag and drop, the Add Clipboard to Pesto shortcut, or capture on open. Background clipboard watching is unavailable on iPhone and iPad. Search, pin, edit, and organize saved clips into collections.
>
> Use Pesto on its own, or turn on encrypted sync with your Mac and other devices through a folder you choose, such as iCloud Drive. Get the native Mac app at copypesto.net/download. Pesto requires no account.
>
> Pesto masks detected secrets until you choose to see them and skips copies that other apps mark as private.
>
> • Search text, titles, notes, tags, and words inside pictures, or use Ask Pesto to turn a sentence into type and date filters
> • Keep pinned clips, color-code clips, and sort them in collections and smart collections
> • Expand snippets with fill-in fields as you paste
> • Edit a clip's text, or format clips with Copy As (letter case, JSON, Markdown, encoding, colors, and hashes)
> • Paste saved text with AutoFill, or use the optional Pesto keyboard in apps that support third-party keyboards
> • Check recent clips and collections from Home Screen and Lock Screen widgets
> • Lock your history with Face ID or Touch ID, and back up anytime with encrypted `.pestobackup` files
> • On iPad: browse collections in a sidebar, use keyboard shortcuts, and drag clips between apps while multitasking
>
> Pesto is free, with no subscription, no analytics, and no tracking. Link previews ask the linked site for its title and picture, and you can turn them off.

Check each line against the build being submitted: a feature that is not in it comes out of the description.

**Keywords (100):** copypesto,copy,paste,clip,snippet,ocr,text,image,search,autofill,keyboard,widget,icloud,lock,private

**What's New (4000):**

> A lighter jar on iPhone and iPad, with every clip wearing its own label and every preview sealed on disk.
>
> • Tailored clip cards across the library, keyboard, and widgets: smart links (GitHub, YouTube, Spotify, Apple Music, Zoom, Figma, Maps, and more), JSON tables with {} headers, diffs, error traces, CLI commands, and YAML, XML, Dockerfile, GraphQL, CSS, and TOML code clips, Markdown checklists, TSV/CSV tables, calendar tiles, addresses, tracking numbers, translucent color swatches, and big emoji glyphs
> • Pick a collection right inside the Share sheet when saving a clip from another app, and act on phone numbers, emails, addresses, dates, coordinates, and tracking numbers with Open With
> • Sidebar navigation in iPad Settings, hardware keyboard shortcuts active right from launch on iPad, improved Accessibility large-text layouts, and every pinned clip shown under Pinned
> • Lighter app footprint, faster PestoKeyboard launch and scrolling, full-size keyboard pictures in light and dark mode, clearer tinted widgets, and newly added widgets that load your clips automatically
> • Concurrent synced text edits are kept as conflict copies instead of overwriting each other, and Clear History and re-copies stay in sync across devices
> • Stronger privacy and hardening: color values and masked secret previews are now encrypted on disk like every other preview, Pesto covers its screen before the app switcher takes a snapshot, purges decrypted caches on lock or clear, hardens link, JSON, and bidi parsing, and lets you Show or Hide multiple sensitive clips at once

Going forward, write What's New following the "Release notes" section of `docs/copy-guide.md`: one subtle Pesto opener or closer, plain scannable bullets, no em dashes, and plain wording for security or privacy changes.

The default upload updates only `en-US`. Other Store listing copy lives in [app-store-localizations.md](app-store-localizations.md).
Verify each storefront separately. The listing language and the language of the app interface can differ.

## App Privacy (the "nutrition label")

- **Data collection: "No, we do not collect data from this app."** Pesto sends nothing to the developer or to anyone
  else: no analytics, no crash reporting SDK, no account (invariant 5, `NetworkGuardTests`). Sync files go to a folder
  the person picks, readable only with their own keys; that is the person's storage, not collection.
- **Tracking:** none (`NSPrivacyTracking` false in every manifest).
- Link previews make a request to the site a clip links to, from the device; Apple's definition of collection is data
  the developer or its partners receive, which this is not. Say so in the review notes if asked.

## Privacy policy for iPhone and iPad

Live at `https://copypesto.net/privacy/#ios` ("On iPhone and iPad" in `copypesto-website/src/pages/privacy.astro`). Keep it aligned with each submitted build (in `1.9.0`, Lock Screen widgets use `.privacySensitive()` redaction rather than a separate Show Clips on Lock Screen toggle).

## Export compliance

`ITSAppUsesNonExemptEncryption` is `NO` in the app's Info.plist. Pesto encrypts only the person's own data (AES-GCM and
HPKE from CryptoKit) to protect it at rest and between their own devices, which is the usual case for the exemption.
**The maintainer confirms this answer**: it is a legal statement, and the reasoning here is not legal advice.

## Notes for the reviewer

> Pesto needs no account and no Mac to review.
>
> - To add clips: copy text in any app, open Pesto and press the Paste button; or share text, a link or a picture to
>   Pesto from the share sheet; or write a note with the **+** (New Clip) button.
> - AutoFill: Test in a plain text field (e.g., Notes), NOT a password field. Pesto's AutoFill extension
>   (`net.copypesto.pesto.autofill`) provides text insertion only (`ProvidesTextToInsert`). `ProvidesPasswords` is also
>   declared in `Info.plist` solely because iOS requires it to list an extension in Settings → General → AutoFill &
>   Passwords and for `ASSettingsHelper` to prompt; Pesto intentionally cancels all password, passkey, and one-time-code
>   requests (`ASExtensionError.failed` / `.credentialIdentityNotFound`) and never stores or fills credentials. To try
>   it: open **Settings → Keyboard & AutoFill → Set Up Keyboard & AutoFill… → Turn On AutoFill…** in Pesto (or
>   Settings → General → AutoFill & Passwords → turn on Pesto), pin a clip in Pesto, then in a plain text field (such
>   as a new event's title in Calendar) long-press → **AutoFill → Passwords → Pesto** and tap a clip. If History Lock is
>   on, tapping **Unlock in Pesto** opens `pesto://unlock` to authenticate.
> - Keyboard: Pesto's keyboard (`net.copypesto.pesto.keyboard`) has no general typing keyboard: it shows the person's own
>   pinned clips, snippets and recent text, a numbers-and-punctuation pad (typed input, available without Full Access),
>   Space, Return, Delete and the Next Keyboard key. It requests Full Access only because iOS opens the app group and the
>   shared Keychain group to a keyboard with Full Access alone; it uses them to read one sealed file the app writes. It
>   makes no network requests, reads only the text you select (to offer saving it, kept only if you do), reads the
>   clipboard only to save a copy when you turned on Save automatically, and sees nothing else
>   typed on another keyboard. Without Full Access it still works
>   (the numbers-and-punctuation pad) and explains where settings live in Pesto. Its search-page letters type only into
>   Pesto's own search field to find a clip, never into the host app; a keyboard that typed letters into apps would see
>   everything the person writes, which Pesto chooses not to. With Full Access on, the keyboard's **Pesto** gear chip
>   opens an inline size panel; tapping **Open Pesto** (the arrow-in-square icon in the top-right corner, or **Open
>   Pesto Settings** / **Keyboard Settings** when no clips are ready) or **Unlock** opens the containing Pesto app to
>   Keyboard & AutoFill settings or Face ID unlock (never other apps). To try it: Settings → General → Keyboard →
>   Keyboards → Add New Keyboard → Pesto, tap Pesto and turn on Allow Full Access; pin a clip in Pesto (choose
>   collections under **Settings → Keyboard & AutoFill** if needed); then in any text field switch keyboards with the
>   globe key and tap the clip.
> - Ask Pesto: Uses on-device Apple Intelligence when available and hides automatically on unsupported devices or when
>   Apple Intelligence is off.
> - Sync is optional: any two devices with Pesto (iPhone, iPad, Mac) and a folder both can open (such as iCloud Drive).
>   It goes through files in that folder; there is no server. Testing pairing by one-time QR code requires a second
>   device (iPhone, iPad, or Mac) running Pesto; sync can also be skipped on the welcome screen.
> - The History Lock (Settings, or the welcome's second step) asks for Face ID before clips show.
> - The widget: add "Recent Clips" from the Home Screen's widget gallery. Tap a clip to copy it.
> - Privacy / Network: Pesto has no server, analytics, or telemetry. With Link Previews on, the device may contact the
>   site linked by a clip for a title, picture, or animated image. Optional sync uses a folder the user chooses.

## Screenshots

App Store Connect needs the largest iPhone (**6.9-inch Display**, `1320 × 2868`) and largest iPad (**13-inch Display**, `2752 × 2064`) sizes, as **opaque 24-bit RGB PNGs (no alpha channel)**.

The pictures are put together in the website repo, with the renderer that made Pesto's film. On a Mac with both repos side by side, in the website repo:

```bash
video/pictures/make.sh store record
```

It captures the app on a Simulator of its own (`scripts/store-set.sh`, `StoreSetTests`), renders the marble, sets the words and writes opaque pictures to `.build/app-store/framed/iphone` (6 pictures) and `.build/app-store/framed/ipad` (5) here, where the uploader looks for them. `video/pictures/make.sh previews record` does the same for the iPhone and the iPad preview video, in `.build/app-store/previews/`. Leave `record` out to redo the words or the layout from the last captures. Its `README.md` says where the words and the layout are.

To upload automatically via the App Store Connect API (`scripts/upload-app-store-screenshots.mjs`, `scripts/upload-app-store-metadata.mjs`, and `make upload-mobile`):
```bash
ASC_KEY_ID=<KEY_ID> ASC_ISSUER_ID=<ISSUER_ID> ASC_PRIVATE_KEY_PATH=~/AuthKey_<KEY_ID>.p8 make upload-mobile
ASC_KEY_ID=<KEY_ID> ASC_ISSUER_ID=<ISSUER_ID> ASC_PRIVATE_KEY_PATH=~/AuthKey_<KEY_ID>.p8 make upload-app-store-metadata
ASC_KEY_ID=<KEY_ID> ASC_ISSUER_ID=<ISSUER_ID> ASC_PRIVATE_KEY_PATH=~/AuthKey_<KEY_ID>.p8 make upload-app-store-screenshots
ASC_KEY_ID=<KEY_ID> ASC_ISSUER_ID=<ISSUER_ID> ASC_PRIVATE_KEY_PATH=~/AuthKey_<KEY_ID>.p8 make upload-app-store-previews
```
Pass `DRY_RUN=1` to `upload-app-store-screenshots`, `upload-app-store-previews` or `upload-app-store-metadata` to validate locally without network calls.

The `iOS App Store` workflow can upload them too, so the key can stay on GitHub. After a retake, on the Mac that made them:

```bash
make send-app-store-media
```

It checks the pictures and the previews against Apple's limits and puts them in a draft GitHub release called `app-store-media`, which only people who can write to the repository see. Then run the workflow with `upload_pictures` on. It uploads the set that was last sent, so send again after every retake.

`upload-app-store-previews` (`scripts/upload-app-store-previews.mjs`) checks both videos against Apple's limits, uploads them to the Asset Library with the poster frame at 9 seconds, waits until Apple has processed them, and puts them on the editable version in place of the earlier previews. A preview that is already there is not sent again.

### Creative Assets (Header and Search)

`make pictures` and `.github/workflows/ios-app-store.yml` run `make render-app-store-artwork` (`scripts/render-app-store-artwork.mjs`) to write opaque 24-bit RGB PNGs into `.build/app-store/artwork/`. The photographs are in `design/app-store/`. To make them again, run `video/pictures/make.sh artwork` in the website repo:

- `universal.png` (`5244 × 2950`, 16:9, Apple Art Safe Area `x=1921, y=660, w=1402, h=962`)
- `header.png` (`3840 × 1646`, 21:9, Apple Art Safe Area `x=1097, y=493, w=1646, h=661`)
- `search.png` (`3840 × 2560`, 3:2, Apple Art Safe Area `x=836, y=765, w=2168, h=1030`) — rendered locally, skipped by default on upload so App Store Search shows the first three iPhone pictures; pass `--only search` to upload explicitly.

To see the safe areas, run `python3 video/pictures/artwork.py <folder> 24 0.3 safe` in the website repo. To upload Creative Assets to App Store Connect's Asset Library via the ASC API (or run the `upload_artwork` job in `.github/workflows/ios-app-store.yml`):

```bash
ASC_KEY_ID=<KEY_ID> ASC_ISSUER_ID=<ISSUER_ID> ASC_PRIVATE_KEY_PATH=~/AuthKey_<KEY_ID>.p8 make upload-app-store-artwork
```

The header can also move. `video/pictures/make.sh motion` in the website repo makes `.build/app-store/motion/header.mp4` (`3840 × 1646`, 18 seconds, 30 frames a second, no sound), and `make upload-app-store-motion` checks it and sends it to the Asset Library. The workflow sends it with `upload_pictures`. Then choose it for the product page header in App Store Connect.

A picture that changed replaces the one stored under its name. Pass `DRY_RUN=1` to validate locally without network calls.

## Hand checks before submitting

The device-only checks in [ios-signing.md](ios-signing.md) ("What only a device can check"), on the build that will be
uploaded (a Release build with the App Store profile), plus the Face ID prompt and its text on a Face ID iPhone. Without
TestFlight, put that build on a device through Xcode (Window → Devices and Simulators) before uploading it.
