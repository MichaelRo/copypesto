<h1 align="center">
  <img alt="" src="Sources/Resources/Assets.xcassets/AppIconBasil.imageset/AppIconBasil.png" height="58" align="absmiddle">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/wordmark-dark.svg">
    <img alt="Pesto" src="docs/images/wordmark-light.svg" height="38" align="absmiddle">
  </picture>
</h1>

<p align="center"><b>Find and paste what you copied earlier.</b></p>

<p align="center">
Pesto is a free, open-source clipboard manager for macOS 15+, iPhone, and iPad. Press ⇧⌘V for a visual shelf of the text, links, pictures, and files you copied. Saved clip content and previews are <a href="docs/guide/privacy-and-security.md">encrypted on disk</a>.
</p>

<p align="center">
  <a href="https://copypesto.net/download/"><strong>Download for Mac</strong></a> ·
  <a href="https://apps.apple.com/app/id6836985597">Get for iPhone &amp; iPad</a> ·
  <a href="https://copypesto.net/docs/">User guide</a> ·
  <a href="https://copypesto.net/#watch">▶ Watch the film</a>
</p>

<p align="center">
  <img alt="MIT License" src="https://img.shields.io/badge/license-MIT-2F7A49">
  <img alt="macOS 15+" src="https://img.shields.io/badge/macOS-15%2B-2F7A49">
  <img alt="iOS and iPadOS 18+" src="https://img.shields.io/badge/iOS%20%26%20iPadOS-18%2B-2F7A49">
  <img alt="No analytics" src="https://img.shields.io/badge/analytics-none-2F7A49">
  <img alt="Swift 6" src="https://img.shields.io/badge/Swift-6-2F7A49">
</p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/shelf-dark.png">
    <img alt="The Pesto shelf: recent clips as tailored cards along the bottom of the screen" src="docs/images/shelf-light.png">
  </picture>
</p>

## Install

```bash
brew install michaelro/copypesto/pesto
```

*(If Homebrew asks to trust the tap, run `brew trust michaelro/copypesto`. Pesto updates itself via Sparkle.)*

- **Direct download (Mac):** Get the Developer ID–signed, notarized DMG (with SHA-256) from [copypesto.net/download](https://copypesto.net/download/) or [GitHub Releases](https://github.com/MichaelRo/copypesto/releases). Requires **macOS 15 or later**.
- **iPhone & iPad:** Free on the [App Store](https://apps.apple.com/app/id6836985597) (**iOS 18 / iPadOS 18 or later**).

Press **⇧⌘V** to open the shelf. Pesto asks for Accessibility access once so Return and **⌘1**–**⌘9** paste directly into the app you were using; everything else works without it ([Getting started](docs/guide/getting-started.md)).

## Highlights

- **Visual bottom shelf (`⇧⌘V`):** Pick clips with arrows, **Return**, or **⌘1**–**⌘9**; join text with **Paste All** (**⌘P**), step through stacks or spreadsheet cells with **Paste One by One** (**⇧⌘P**), and keep multi-file Finder copies and animated GIFs intact.
- **Tailored card faces:** Code, diffs, tables, checklists, JSON, colors with alpha, emojis, named symbols, tracking numbers, dates, and recognized links (GitHub and self-hosted GitHub Enterprise PRs/issues/commits, YouTube, Spotify, Zoom, Maps, WhatsApp, and more — parsed locally with zero network requests) each get a calm, readable card.
- **On-device search & Ask Pesto:** Search words, English meaning, OCR text inside screenshots, and visible card labels, or filter by type, date, app, and tags. **Ask** turns plain sentences like *"links from today"* into filters using Apple Intelligence where available and built-in rules elsewhere.
- **Snippets, transforms & Undo:** Fill-in snippets (`{{input}}`, `{{choice}}`), 40 **Paste As / Copy As** transforms (including structured JSON, Markdown, and Clean Command), entity actions (Calendar, Maps, tracking), and 20-step encrypted in-memory **Undo** (**⌘Z**).
- **Collections & native Mac craft:** Static, smart, and Touch ID–locked collections; `.pesto` collection export; Solid or Liquid Glass shelf (macOS 26+); plus Shortcuts, AppleScript, `pesto://` URLs, Control Center, desktop widget, and a `pesto` CLI (built from source).
- **Zero-server backup & sync:** Both off until turned on. Encrypted single-file backup (`.pestobackup`) and per-device encrypted folder sync (iCloud Drive or any folder, post-quantum hybrid X-Wing + ML-DSA-65 on OS 26+ with X25519/Ed25519 fallback). Sync propagates deletes, so it is not a backup.
- **Import from 11 apps:** Read-only import from Paste, Maccy, Alfred, CleanClip, PasteNow, CopyClip, PastePal, Pastebot, Clipy, Flycut, Unclutter, and Raycast snippet exports ([Moving from another app](docs/guide/moving-from.md)).

See [Every feature, in detail](docs/feature-reference.md) or [copypesto.net/features](https://copypesto.net/features/).

## iPhone & iPad

The free companion app brings the same encrypted local library, **Pesto keyboard**, **AutoFill**, **Share sheet** collection picker, and Home Screen / Lock Screen widgets, with optional folder sync to your Mac ([Pesto on iPhone and iPad](docs/guide/iphone-and-ipad.md)).

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/iphone-dark.png">
    <img alt="Pesto on iPhone: library, Pesto keyboard in Messages, and Home Screen widget" src="docs/images/iphone-light.png" width="90%">
  </picture>
</p>

<details>
<summary>See Pesto on iPad (and 25 tailored card faces)</summary>
<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/ipad-dark.png">
    <img alt="Pesto on iPad showing collections sidebar and tailored clip cards" src="docs/images/ipad-light.png" width="88%">
  </picture>
</p>
</details>

## Privacy & security

- **Encrypted at rest:** Payloads, previews (including color values and masked secret previews), titles, notes, tags, and search vectors are AES-256-GCM encrypted under a per-install login Keychain key (`…ThisDeviceOnly`). No account, no analytics, no server.
- **Sandboxed helper processes:** Remote link/GIF fetches run in App-Sandboxed `PestoMediaHelper.xpc` and untrusted image/SVG/PDF decoding runs in networkless `PestoImageDecoder.xpc`, isolated from your Keychain keys and history store.
- **Secrets & exclusions:** Card numbers, API keys, JWTs, password lines, and 2FA setup QR codes (`otpauth://`) are masked on the shelf and never indexed; concealed copies from password managers are ignored. Optional Touch ID **History Lock** and **Clear Everything**.
- **On-device AI only:** No clip content is ever sent to an AI service. Every AI action uses Apple Intelligence locally on supported devices.
- **Short, test-enforced network allowlist:** Signed Sparkle update checks, optional link/GIF previews (switchable off in Privacy), and links you explicitly open.

Full threat model and exceptions: [Privacy and security](docs/guide/privacy-and-security.md) · [ADRs](decisions/).

## Why Pesto

I had paid for Paste, and my purchase stopped covering new versions when it moved to a subscription. Looking for a native replacement with a visual shelf, encrypted local history, and reusable clips, I ended up building Pesto from scratch and releasing it free and open source — later adding the iPhone and iPad companion with optional folder sync.

## Documentation

| | |
|---|---|
| [Using Pesto](docs/guide/using-pesto.md) | The shelf, search, collections, pasting, and shortcuts |
| [Pesto on iPhone and iPad](docs/guide/iphone-and-ipad.md) | Library, keyboard, AutoFill, Share sheet, widgets, and sync |
| [Settings](docs/guide/settings.md) & [Automation](docs/guide/automation.md) | Every pane, URL scheme, AppleScript, Shortcuts, and CLI |
| [Privacy and security](docs/guide/privacy-and-security.md) | Encryption, exclusions, network allowlist, and what encryption does not cover |
| [Every feature, in detail](docs/feature-reference.md) | Complete reference list |
| [Moving from another app](docs/guide/moving-from.md) · [Troubleshooting](docs/guide/troubleshooting.md) · [FAQ](docs/guide/faq.md) | Imports and help |

## Build from source

Written in Swift 6 with SwiftUI and AppKit (macOS 15+; Xcode 27 builds everything, Xcode 26 builds without Describe Image and picture screening).

```bash
git clone https://github.com/MichaelRo/copypesto.git && cd copypesto
export PATH="$(scripts/install-tools.sh):$PATH"   # pinned xcodegen, swiftformat, swiftlint
git config core.hooksPath .githooks
make test-core       # fast Core & regression suite, no signing needed
make setup-signing   # once: local cert so macOS keeps permissions across builds
make run             # build and launch Pesto.app
```

See [docs/development.md](docs/development.md), [CONTRIBUTING.md](CONTRIBUTING.md), [decisions/](decisions/), [SECURITY.md](SECURITY.md), and [SUPPORT.md](SUPPORT.md).

Pesto is built with AI coding tools (Claude and Gemini) under human design, architecture decision records ([decisions/](decisions/)), and automated security and privacy verification on every change.

## Support & license

Pesto is free with every feature unlocked on every install ([ADR 0001](decisions/0001-free-and-open-source-no-feature-gating.md)). Report issues via **Support** in Pesto Settings or GitHub Issues; optional support via [GitHub Sponsors](https://github.com/sponsors/MichaelRo) unlocks nothing. Release history: [CHANGELOG.md](CHANGELOG.md).

Code is licensed under [MIT](LICENSE) (third-party notices: [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md)). The MIT license covers code only and does not cover the Pesto name, jar icon/logo, wordmark, or artwork; see [TRADEMARKS.md](TRADEMARKS.md) if you plan to fork.
