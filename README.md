<h1 align="center">
  <img alt="" src="Sources/Resources/Assets.xcassets/AppIconBasil.imageset/AppIconBasil.png" height="60" align="absmiddle">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/wordmark-dark.svg">
    <img alt="Pesto" src="docs/images/wordmark-light.svg" height="40" align="absmiddle">
  </picture>
</h1>

<p align="center"><b>Find and paste what you copied earlier.</b></p>

<p align="center">
Pesto is a free, open-source clipboard manager for macOS 15 and later. Press ⇧⌘V to bring up a visual shelf of the text, links, pictures and files you copied. Pick a clip and press Return to paste it. Saved clip content is <a href="docs/guide/privacy-and-security.md">encrypted on disk</a>; color values are the exception.
</p>

<p align="center">
  <a href="https://copypesto.net/download/"><strong>Download for Mac</strong></a> ·
  <a href="https://apps.apple.com/app/id6836985597">Get for iPhone &amp; iPad</a> ·
  <a href="https://copypesto.net/docs/">Read the guide</a>
</p>

<p align="center">
  <img alt="MIT License" src="https://img.shields.io/badge/license-MIT-2F7A49">
  <img alt="macOS 15+" src="https://img.shields.io/badge/macOS-15%2B-2F7A49">
  <img alt="Free" src="https://img.shields.io/badge/price-free-2F7A49">
  <img alt="No analytics" src="https://img.shields.io/badge/analytics-none-2F7A49">
  <img alt="Swift 6" src="https://img.shields.io/badge/Swift-6-2F7A49">
</p>

<p align="center">
  <a href="https://copypesto.net/#watch">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="docs/video/film-dark.jpg">
      <img alt="The finest paste. Basil leaves and pine nuts over a marble mortar with Pesto’s name on it." src="docs/video/film-light.jpg">
    </picture>
  </a>
</p>

<p align="center"><a href="https://copypesto.net/#watch">▶ Watch the film</a></p>

> **Status:** Pesto is available from the [Releases page](https://github.com/MichaelRo/copypesto/releases) and
> from [copypesto.net/download](https://copypesto.net/download), with its SHA-256. Requires **macOS 15 or later**. Some
> features use Apple Intelligence and say so where they do. Signed with an Apple Developer ID and notarized by Apple.

> **Official downloads:** Use [copypesto.net/download](https://copypesto.net/download/) for the native Mac app and the
> [App Store](https://apps.apple.com/app/id6836985597) for iPhone and iPad.

## Why Pesto

I had paid for Paste, and my purchase stopped covering new versions when it moved to a subscription. When it looked like
my old version would stop working with a macOS update, I looked for a replacement. I wanted a visual shelf, an encrypted
history on my Mac, and a way to keep the clips I use again. I tried other apps and ended up building the one I wanted
from scratch.

I made Pesto free and open source so anyone looking for a Mac clipboard manager could use it. Later I built the iPhone
and iPad companion so I could save and reuse clips away from my Mac, with optional sync between my devices.

## What it does

Press **⇧⌘V** and your history slides up as a shelf of clips. Arrow to a clip and press Return, or press **⌘1** to
**⌘9**. With Accessibility access, Pesto pastes into the app you were using. Otherwise it copies the clip so you can
press **⌘V** yourself.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/shelf-dark.png">
    <img alt="The Pesto shelf: recent clips as cards along the bottom of the screen" src="docs/images/shelf-light.png">
  </picture>
</p>

- **Paste All** (**⌘P**) joins the selected text clips with a blank line and pastes them at once.
- **Paste One by One** (**⇧⌘P**) pastes the first clip, then the next on each plain ⌘V. A clip's own lines or spreadsheet cells can be pasted one by one too, with Tab or Return pressed after each.
- **Show Details** (**⌘I**) opens any clip in a window of its own, drawn as its card, to rename it, color it, pin it,
  tag it, note it or file it, and **Edit Text** (hold **⌥** on *Show Details*, or **⌥⌘I** in the menu) fixes a typo or
  trims a link there, saved as you leave it; the clip keeps its place, and **⌘Z** takes a change back.
  A title shows above the clip's content (a link keeps its page title beneath it), and a hidden secret keeps its title.
- **Color** a clip with one of ten colors (Red, Orange, Yellow, Green, Blue, Purple, Pink, Teal, Brown, Graphite) from its menu.
  A colored card carries a short tab of the color on its top edge. A text card also gets a light wash of the color. Any card
  without the wash shows a dot of the color in its line of facts. A smart collection can gather the clips of one color.
- **Undo** (**⌘Z**) takes back a delete or an edit, and **⇧⌘Z** does it again.
- **Secrets** such as card numbers and keys are masked on the shelf until you choose Show; so is a picture whose text
  holds one, such as a photo of a card, which shows its picture only after Touch ID or your password. **Treat as Secret** hides
  any other text, and **Not a Secret** shows one Pesto masked by mistake. **Mark as Sensitive** covers any clip,
  whatever the content filter is set to, and **Always Cover Clips from** an app covers each new copy from it. Pesto
  remembers those choices on that Mac, and Settings shows the text behind a remembered one after Touch ID.
- **Copy Recognized Text** copies all the text Pesto read in a screenshot, from the menu or the hover card. The text becomes a clip of its own and the picture stays where it is.
- **Decode JWT** reads a masked token's header, payload and expiry on your Mac after Touch ID, without showing the signature.
- **Review Your Setup** (Settings → General) brings back setup's choices with their switches, and points to the few worth a look, each with the reason from this Mac's own counts, such as copies from your other devices it skipped.

On iPhone and iPad, drag a clip onto a collection chip to file it, or onto the + to file it in a new collection. A card's menu ends *Move to Collection* with *New Collection…*, and with several clips selected Color, Pin, Move to Collection and the Privacy actions (Mark as Sensitive, Treat as Secret) act on all of them. The iPad sidebar accepts the same drop.
Synced clips can show their source app on the card and the sending device in clip details.
Use *Set Expiry* in a clip’s menu to keep it for one hour, 24 hours or one week.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/iphone-dark.png">
    <img alt="Pesto on iPhone: the library, the Pesto keyboard putting an address into a message, and the widget on the Home Screen" src="docs/images/iphone-light.png" width="88%">
  </picture>
</p>

More in [Pesto on iPhone and iPad](docs/guide/iphone-and-ipad.md).

## Type to find it

Search matches words, meaning (in English) and the text inside pictures, all on your Mac. Filter by type, date or app. Or ask: type
“links from today”, press **Ask**, and Pesto turns your words into filters. It uses Apple Intelligence when your Mac
has it, and simple rules when it does not.

[![The search “gate” finds a boarding pass with Gate B7 printed on it.](docs/video/search.webp)](https://copypesto.net/features/#find)

[Watch the picture search](https://copypesto.net/features/#find)

<p align="center"><img alt="Ask Pesto turning a sentence into filters" src="docs/images/ask-pesto.png"></p>

More in [Using Pesto](docs/guide/using-pesto.md).

## A clipboard that remembers, and shows what it sends

- Your history is **encrypted on your Mac** with AES-256-GCM, under a key kept in your login Keychain. No account, no
  analytics, and no server that receives your clips. Remote link/GIF fetches and untrusted image, SVG, and PDF decoding run in separate App-Sandboxed Mac helper processes (`PestoMediaHelper.xpc` and networkless `PestoImageDecoder.xpc`) isolated from your Keychain keys and encrypted store. Backup is off until you turn it on, and it is one encrypted file
  that opens with your passphrase or recovery key, even in iCloud Drive. Optional folder sync uses quantum-resistant hybrid key exchange (X-Wing:
  ML-KEM-768 + X25519) on macOS 26 and iOS and iPadOS 26 or later. Sync files carry hybrid Ed25519 + ML-DSA-65
  signatures, with X25519 and Ed25519 fallback on macOS 15 and iOS and iPadOS 18.
- **Secrets** (card numbers, keys, tokens, password lines) are masked on the shelf and never indexed, though a bare
  password can look like ordinary text. Copies that an app
  marks as concealed, such as those from password managers, are ignored.
- **No clip is sent to an AI service.** On-device AI runs with Apple Intelligence on your Mac, and only there.
- Pesto makes only a few requests: update checks and downloads, link previews and GIF fetches (on from setup for a new install, switchable in Privacy), and links you open.
- Optional Touch ID lock, and **Clear Everything** in Settings, under Data.

The full list of what is stored and sent, including what encryption does *not* protect, is in
[Privacy and security](docs/guide/privacy-and-security.md).
On iPhone and iPad, Lock Screen widgets respect iOS privacy settings for clip previews.

## Clips that know what they are, and more

- **Smart clips.** A date offers *Add to Calendar*, a parcel number offers *Track*, an address opens in Maps, a phone
  number calls.
- **Snippets that ask.** A snippet can ask for a name, a choice or an optional paragraph when you paste it, in a small
  panel over the app you are in, and starts with what you typed last time. When you copy messages that differ only in a few
  words, Pesto offers one snippet with a fill-in for what changes, and *Make Snippet…* in any text clip's window turns
  that clip into one. All of it runs on your Mac.
  On iPhone and iPad, review each answer before inserting. The Pesto keyboard can place the cursor inside the snippet.
- **Cards that fit the clip.** One to three emojis fill the card, and a single symbol shows its Unicode name (such as *Em Dash*). Tables, Markdown checklists and quotes, code diffs, terminal commands, stack traces, JSON, emails, phone numbers, tracking numbers, dates, IPv4 addresses, UUIDs, Git SHAs and links from recognized sites (GitHub, YouTube, Spotify, Zoom, WhatsApp, Maps and more, all parsed locally with zero network requests) each get a tailored card face — and visible card labels like *YouTube*, *UPS* or *Em Dash* are searchable too.
- **GIFs move.** A GIF copied from Safari, Finder or a chat plays on its card; one copied from Chrome, Arc or Edge plays too,
  because Pesto fetches the GIF the browser pointed to (with Link Previews on; the browser only hands over the first frame).
- **Files stay together.** Copy five files in Finder and you get one clip that pastes all five back, with icons,
  names and a warning if one has moved.
- **Sensitive content, your way.** Blur or hide links to adult sites, and pictures your Mac's on-device model flags
  (macOS 27, best effort, so it can miss things). Mark any clip as sensitive, and find them all again with one filter.
  Return and a double click paste a hidden clip without showing it; showing it is always your choice.
- **Strict** on Mac, iPhone, and iPad requires on-device screening before saving a new picture or GIF.
  It skips locally flagged links and hides previously flagged clips.
- **Only this Mac, unless you say otherwise.** Copies from your iPhone or another Mac reach Pesto through Universal
  Clipboard. Setup keeps them on for a new install (you can switch them off in Privacy); find them with the Other Devices filter.
- **On-device AI** (needs Apple Intelligence on macOS 26 or later; Describe Image needs macOS 27): summarize,
  translate (into English, or English into Spanish), extract, describe a picture. Hidden on a Mac that cannot run them; grayed out with the reason when a setting or a download would fix it.
- **Encrypted backup.** One encrypted file for this Mac in iCloud Drive or a folder you choose, protected by a
  passphrase or a recovery key you can show again later. The *Back up this Mac* switch is off until you turn it on, and
  per Mac. Restoring on another Mac is a manual step that counts what it would add before you confirm it. On iPhone and
  iPad, *Back Up Now…* saves the same kind of file through Files, and *Restore from Backup…* opens one from any device.
  Pesto has no server that receives the file. Exporting text history as JSON on iPhone or iPad asks for fresh device
  authentication when the History Lock is on. On Mac, Pesto checks the lock after you choose the export destination.
- **Sync between your devices.** *Sync with my other devices* is off until you turn it on, and per device: Macs,
  iPhones and iPads. Each device writes its own encrypted files into a folder in iCloud Drive, or one you choose, and merges the others',
  with a key separate from the one that protects your history, a read-only list of the devices it has checked, *Reset
  Sync* if one is lost, and secrets staying on the device that copied them unless you choose. An iPhone or iPad joins by scanning a
  one-time pairing code in Pesto, which holds no key. Deleting a clip on one device deletes it
  on all, so it is not a backup. Pesto has no server that receives the files.
- **Collections**, each of which can be locked on a device behind Touch ID or Face ID (its clips then show only on its own chip and never leave Pesto), shared as `.pesto` files that carry pictures (never secrets or file paths), imported from the shelf or by opening the file; paste as plain text, and drag a clip into any app or onto the Desktop. A click picks a clip and a
  double click pastes it.
- **On iPhone and iPad**, reorder clips by dragging them within a manual collection.
- **On iPhone and iPad**, tap the Paste icon to save a copy, or touch and hold the plus button to choose a note or snippet.
- **Paste As and Copy As.** 39 transforms (case, lines, broken-line repair, Clean AI Formatting, Base64, escaping, hashes and more), and two that appear only when a clip
  fits: *JSON* (a JSON document indented, or spreadsheet rows as a JSON list) and *Markdown* (formatted text, links,
  lists and tables from a web page or a document).
- **Undo history.** The last 20 actions are kept in memory, encrypted, and forgotten when you lock, clear or quit.
- **Coming from another clipboard manager?** Import from Paste and ten others: Maccy, Alfred, CleanClip, PasteNow,
  CopyClip, PastePal, Pastebot, Clipy, Flycut and Unclutter. Pesto reads a copy of the library and leaves the original
  alone. Snippets come in from Raycast's JSON export. See [Moving from another app](docs/guide/moving-from.md).
- **Yours to script.** Shortcuts, Spotlight and a Control Center button (macOS 26 and later), a Recent Clips desktop
  widget in releases signed for it (recent, pinned or one collection's clips; encrypted, never a secret, nothing while the
  history is locked), a `pesto://` URL scheme,
  AppleScript, a Copy to Pesto item in the Services menu, a Copy Text to Pesto action in Shortcuts, and a command-line tool you can build from source. A Hide Clip Contents action (menu bar, Shortcuts or a
  Focus) blurs your clips for a screen share.
- **Made for the Mac.** A Solid or a Liquid Glass shelf surface (Glass needs macOS 26 and switches to Solid when Reduce Transparency is on), light and dark, four themes (Basil, Parmesan,
  Pine nut, Mortar), an accent color and an app icon of your choice (the theme's own by default), Reduce Motion respected, keyboard
  first.

<p align="center"><img alt="Hidden clips on the shelf: a card number, two API keys, and a password" src="docs/images/sensitive-card.png"></p>

The shelf in each theme: Basil, Parmesan, Pine nut and Mortar.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/theme-basil-dark.png">
    <img alt="The shelf in the Basil theme" src="docs/images/theme-basil-light.png" width="49%">
  </picture>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/theme-parmesan-dark.png">
    <img alt="The shelf in the Parmesan theme" src="docs/images/theme-parmesan-light.png" width="49%">
  </picture>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/theme-pine-nut-dark.png">
    <img alt="The shelf in the Pine nut theme" src="docs/images/theme-pine-nut-light.png" width="49%">
  </picture>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/theme-mortar-dark.png">
    <img alt="The shelf in the Mortar theme" src="docs/images/theme-mortar-light.png" width="49%">
  </picture>
</p>


## Install

- **Homebrew (optional).** Run `brew install michaelro/copypesto/pesto` to install the notarized disk image from the
  Releases page. If Homebrew prompts to trust the tap, run `brew trust michaelro/copypesto`. Homebrew checks its
  SHA-256 and can be a version behind. Pesto updates itself, so `brew upgrade` leaves it alone unless you add `--greedy`.
  Remove it with `brew uninstall --cask pesto`.
- **Download.** Get Pesto from the [Releases page](https://github.com/MichaelRo/copypesto/releases) or from
  [copypesto.net/download](https://copypesto.net/download), check the SHA-256 shown there, open the disk image and drag
  Pesto to Applications.
- **iPhone and iPad.** Get [Pesto on the App Store](https://apps.apple.com/app/id6836985597) (iOS 18 or iPadOS 18
  or later). It is free, with every feature, and syncs with your Macs through the same iCloud Drive folder when you
  turn sync on.
- **Source.** Build it yourself; see For developers below. The `pesto` command-line tool is in the source tree and is
  not part of the download yet (`make build-cli`).

Then press **⇧⌘V**. Pesto asks for **Accessibility** access once, so it can paste into other apps for you and notice a
double ⌘C (the optional append shortcut). Everything else works without it.

[Getting started](docs/guide/getting-started.md) walks through it.
On iPhone and iPad, the Pesto keyboard’s **System** size uses the space iOS provides and grows when needed. With Full Access on, it can save copies automatically while open or save selected text with *Save Selection*, and shows what it saved right away.

## Read more

| | |
|---|---|
| [Using Pesto](docs/guide/using-pesto.md) | The shelf, search, collections, pasting, shortcuts |
| [Pesto on iPhone and iPad](docs/guide/iphone-and-ipad.md) | Adding clips, AutoFill, the keyboard, widgets, sync and backup |
| [Settings](docs/guide/settings.md) | Every setting, pane by pane |
| [Privacy and security](docs/guide/privacy-and-security.md) | What is stored, what is encrypted, what is never captured |
| [Automation](docs/guide/automation.md) | URL scheme, AppleScript, command line, Shortcuts |
| [Every feature, in detail](docs/feature-reference.md) | The full reference list |
| [Troubleshooting](docs/guide/troubleshooting.md) and [FAQ](docs/guide/faq.md) | When something does not work |

## For developers

Pesto is written in Swift 6 with SwiftUI and AppKit. It needs macOS 15 or later. Xcode 27 builds everything; Xcode 26 builds it without Describe Image and picture screening.

```bash
git clone https://github.com/MichaelRo/copypesto.git && cd copypesto
export PATH="$(scripts/install-tools.sh):$PATH"   # the pinned xcodegen, swiftformat and swiftlint (scripts/tool-versions.env)
git config core.hooksPath .githooks
make setup-signing   # once: a local signing certificate, so macOS keeps Pesto's permissions between builds
make run             # build and open Pesto.app
make test-core       # the fast tests, no Xcode project needed
```

Architecture, how to build and test it, the security invariants and the project's working agreements are in
[docs/development.md](docs/development.md) and [CONTRIBUTING.md](CONTRIBUTING.md). Every important decision has an
[ADR](decisions/). Security reports: [SECURITY.md](SECURITY.md). Help: [SUPPORT.md](SUPPORT.md).

Pesto is written with AI coding tools (Claude and Gemini) under human design, architecture records ([decisions/](decisions/)) and a verification suite that checks the security and privacy rules on every change.

## Support

Open **Support** in Pesto Settings to report a bug, request a feature, or contact support.

Pesto is free, and every feature is free on every install. If you want to support its development, there is a
[GitHub Sponsors](https://github.com/sponsors/MichaelRo) button on this repository. Donations unlock nothing in the app
([ADR 0001](decisions/0001-free-and-open-source-no-feature-gating.md)).

The early history was condensed before the repository went public; `CHANGELOG.md` lists what each release changed.

## License and name

The code is [MIT](LICENSE). Third-party notices: [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md). The MIT license
covers the code; it does not cover the Pesto name, the logo and app icon (the jar with its lowercase p, and the wordmark) or the artwork. You are
welcome to use them to say that you use, review or write about Pesto; see [TRADEMARKS.md](TRADEMARKS.md) if you plan to fork.
