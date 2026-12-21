# The iPhone and iPad app on the App Store

What App Store Connect asks for, answered for Pesto, and what still needs the maintainer. The Mac app is not on the
App Store and does not change (Developer ID, notarized). Signing and the developer portal are in
[ios-signing.md](ios-signing.md). The website keeps its rule of never claiming an iPhone app until one is released.

## Before the first upload

- [ ] An App Store Connect record for `net.copypesto.pesto`, platform iOS (the maintainer; the bundle ID is the Mac
      app's on purpose, ADR 0020, so the sync key can arrive through iCloud Keychain).
- [ ] A distribution certificate and an App Store profile for the app and its four extensions
      (`.share`, `.autofill`, `.widget`, `.keyboard`), each with the app group `group.net.copypesto.pesto` and the Keychain groups
      in [ios-signing.md](ios-signing.md).
- [x] A privacy policy URL (`https://copypesto.net/privacy/`, including `#ios` "On iPhone and iPad"). App Store Connect requires one even for an app that collects nothing.
- [x] The export compliance answer, confirmed by the maintainer (`ITSAppUsesNonExemptEncryption = NO` in `Pesto.yml`).
- [ ] The screenshots below.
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
| Marketing URL | `https://copypesto.net/` |

**Promotional text (170):** Search everything you copy, even text in pictures. Encrypted on your device, with AutoFill, a keyboard, widgets, and optional Mac folder sync. No account, no server.

**Description:**

> Everything you copy, encrypted on your iPhone or iPad. Optionally sync with your Mac and other devices through a folder you choose, such as iCloud Drive. Pesto seals your clips so only your devices can open them; there is no Pesto server and no account.
>
> iOS does not allow background clipboard watching. Add clips with Paste, capture on open, the Share sheet, drag and drop, or the Add Clipboard to Pesto shortcut. Search, pin, edit, and organize clips into collections.
>
> Pesto masks secrets (passwords, keys, and card numbers) until you ask to see them. Pesto never keeps copies an app marks as private.
>
> • Search text, titles, notes, tags, and words inside pictures, or use Ask Pesto to turn a sentence into type and date filters
> • Keep pinned clips, color-code clips, and sort them in collections and smart collections
> • Expand snippets with fill-in fields as you paste
> • Edit a clip's text, or format clips with Copy As (letter case, JSON, Markdown, encoding, colors, and hashes)
> • Paste clips into any app with AutoFill (text only, never passwords) or the optional Pesto keyboard, which makes no network requests
> • Check recent clips and collections from Home Screen and Lock Screen widgets
> • Lock your history with Face ID or Touch ID, and back up anytime with encrypted `.pestobackup` files
> • On iPad: browse with a sidebar, keyboard shortcuts, drag and drop, and every multitasking size
>
> Pesto is free, with no subscription, no analytics, and no tracking. Link previews ask the linked site for its title and picture, and you can turn them off.

Check each line against the build being submitted: a feature that is not in it comes out of the description.

**Keywords (100):** copypesto,copy,paste,clip,snippet,ocr,text,image,search,autofill,keyboard,widget,icloud,lock,private

**What's New (4000):**

> A tighter lid on the jar and a smoother ride on iPhone and iPad.
>
> • Faster launch and smoother scrolling: launch migrations, link preview cache loading, and sync folder startup now run off the main thread
> • One-tap .pesto collection import straight from the Share sheet, plus clearer icons for .pesto files
> • Hide pictures with Treat as Secret, and confirm per-clip Not a Secret overrides behind Face ID, Touch ID, or your passcode without relaxing future detection
> • Language-agnostic Ask Pesto search (including Hebrew), newest-first AutoFill All, and a Paste button that hides automatically once a copy is added
> • Larger animated GIF support (up to 16 MB with adaptive downsampling) and better embossed card number recognition in pictures
> • Security and sync hardening: pinned peer post-quantum keys per epoch, stricter History Lock clock-rollback checks for AutoFill and the keyboard, immediate cache purges on lock or key loss, and cleaner Sync reset recovery

Going forward, write What's New following the "Release notes" section of `docs/copy-guide.md`: one subtle Pesto opener or closer, plain scannable bullets, no em dashes, and plain wording for security or privacy changes.

Parked since ADR 0001 (Pesto ships in English only): localized App Store metadata for Spanish (`es`), French (`fr`), German (`de`), Japanese (`ja`), Simplified Chinese (`zh-Hans`), Portuguese (`pt-BR`), Hebrew (`he`), Russian (`ru`), Ukrainian (`uk`), Korean (`ko`), Italian (`it`), and Czech (`cs`) is kept in [app-store-localizations.md](app-store-localizations.md).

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
>   as Notes) long-press → **AutoFill → Pesto** and tap a clip. If History Lock is on, tapping **Unlock in Pesto** opens
>   `pesto://unlock` to authenticate.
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
> - Privacy / Network: Pesto has no server, no analytics, and no telemetry. The only outbound network request the app
>   can make is optional, user-toggleable link preview fetching directly to a URL the user copied (for title and
>   thumbnail), which is not developer data collection.

## Screenshots

App Store Connect needs the largest iPhone (**6.9-inch Display**, `1320 × 2868`) and largest iPad (**13-inch Display**, `2752 × 2064`) sizes, as **opaque 24-bit RGB PNGs (no alpha channel)**.

`make pictures` runs `StoreScreenshotTests` (`Tests/PestoMobileUITests`, seeded with `PESTO_UITEST_SEED=marketing`) and `StoreExtensionScreenshotTests` (`Tests/PestoMobileTests`, rendering the real `KeyboardRootView`, `RecentClipsView`, and `InsertPickerView`), exports raw shots to `.build/app-store/raw/`, and runs `make frame-app-store-screenshots` (`scripts/frame-app-store-screenshots.mjs`) to produce captioned, opaque RGB frames in `.build/app-store/framed/`:

- **iPhone (6.9-inch, `.build/app-store/framed/iphone/`):** `01-library`, `02-keyboard`, `03-search-in-pictures`, `04-widget`, `05-snippet-fill`, `06-autofill`, `07-copy-as`, `08-sync`
- **iPad (13-inch, `.build/app-store/framed/ipad/`):** `01-library`, `02-keyboard`, `03-inspector`, `04-smart-rules`, `05-collections`

Drop-in files in `.build/app-store/manual/` (`iphone-keyboard.png`, `iphone-widget.png`, `iphone-autofill.png`, `ipad-keyboard.png`) still override the automated extension shots if ever needed.

To upload automatically via the App Store Connect API (`scripts/upload-app-store-screenshots.mjs`, `scripts/upload-app-store-metadata.mjs`, and `make upload-mobile`):
```bash
ASC_KEY_ID=<KEY_ID> ASC_ISSUER_ID=<ISSUER_ID> ASC_PRIVATE_KEY_PATH=~/AuthKey_<KEY_ID>.p8 make upload-mobile
ASC_KEY_ID=<KEY_ID> ASC_ISSUER_ID=<ISSUER_ID> ASC_PRIVATE_KEY_PATH=~/AuthKey_<KEY_ID>.p8 make upload-app-store-metadata
ASC_KEY_ID=<KEY_ID> ASC_ISSUER_ID=<ISSUER_ID> ASC_PRIVATE_KEY_PATH=~/AuthKey_<KEY_ID>.p8 make upload-app-store-screenshots
```
Pass `DRY_RUN=1` to `upload-app-store-screenshots` or `upload-app-store-metadata` to validate locally without network calls.

### Creative Assets (Header and Search)

`make pictures` and `.github/workflows/ios-app-store.yml` also run `make render-app-store-artwork` (`scripts/render-app-store-artwork.mjs`) to generate opaque 24-bit RGB PNGs in `.build/app-store/artwork/`, on the release-art ground (`docs/design/release-art.md`):

- `universal.png` (`5244 × 2950`, 16:9, Apple Art Safe Area `x=1921, y=660, w=1402, h=962`)
- `header.png` (`3840 × 1646`, 21:9, Apple Art Safe Area `x=1097, y=493, w=1646, h=661`)
- `search.png` (`3840 × 2560`, 3:2, Apple Art Safe Area `x=836, y=765, w=2168, h=1030`) — rendered locally, skipped by default on upload so App Store Search shows the three framed portrait iPhone screenshots; pass `--only search` to upload explicitly.

Pass `DEBUG_GUIDES=1 make render-app-store-artwork` to also write safe-area and 10%-inset overlay PNGs into `.build/app-store/artwork/guides/`. To upload Creative Assets to App Store Connect's Asset Library via the ASC API (or run the `upload_artwork` job in `.github/workflows/ios-app-store.yml`):

```bash
ASC_KEY_ID=<KEY_ID> ASC_ISSUER_ID=<ISSUER_ID> ASC_PRIVATE_KEY_PATH=~/AuthKey_<KEY_ID>.p8 make upload-app-store-artwork
```

Pass `DRY_RUN=1` to validate locally without network calls.

## Hand checks before submitting

The device-only checks in [ios-signing.md](ios-signing.md) ("What only a device can check"), on the build that will be
uploaded (a Release build with the App Store profile), plus the Face ID prompt and its text on a Face ID iPhone. Without
TestFlight, put that build on a device through Xcode (Window → Devices and Simulators) before uploading it.
