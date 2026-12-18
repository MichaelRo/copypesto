# Decisions

Architecture decision records: the decisions that shape Pesto and the reasons behind them. Read the one that governs
an area before changing it. Each is one page: why, what was decided, what it costs, and which docs it touches.

An accepted record is not edited once the project is public. A change of direction is a new record that says which one
it supersedes, and the old one's status line points to it. Smaller designs that are not decisions (how snippets and
suggestions work, the notch proposal) live in `docs/design/`.

| ADR | Decision |
|---|---|
| [0001](0001-free-and-open-source-no-feature-gating.md) | Pesto is free and open source, every feature ships on every install, it installs as one copy in Applications, and it ships in English until native-reviewed |
| [0002](0002-clip-data-is-sealed-at-rest.md) | Clip data is sealed at rest and bound to its item, Clear Everything replaces the key, and the plaintext exceptions are listed |
| [0003](0003-secrets-are-masked-and-shown-on-request.md) | Secrets are masked and shown on request, one authentication window guards protected actions, covers leak nothing, and Strict filtering admits only verified content |
| [0004](0004-what-is-never-captured.md) | Built-in exclusions are permanent, a timed allowance keeps hidden copies, and other devices' copies are controlled by one setting |
| [0005](0005-no-network-but-a-short-list-and-ai-on-the-device.md) | Pesto uses the network only for a closed list, and every AI feature runs on the device |
| [0006](0006-the-capture-pipeline.md) | The watcher polls on an input-driven timer, a copy shows at once and waits for its full verdict before revealing pixels, and ingest is bounded |
| [0007](0007-storage-and-app-state.md) | Clips live in a light item and a sealed blob inside PestoCore, one observable history store feeds the shelf, collections keep a clip's place, and Core is a one-way graph |
| [0008](0008-undo-keeps-sealed-snapshots-in-memory.md) | Undo and redo restore deletes and edits from sealed snapshots kept in memory |
| [0009](0009-the-shelf-and-paste.md) | The Mac shelf pastes cleanly, searches in one three-zone Find bar, offers a non-activating hover card, and splits clips into stacks |
| [0010](0010-backup.md) | Backups are encrypted, chunk-authenticated `.pestobackup` files with strong passphrases, guarded auto-backup on Mac and manual Files backup on iOS |
| [0011](0011-read-only-surfaces.md) | Importers, `.pesto` collection files, the CLI and AppleScript are bounded surfaces that never bypass ingest or open the store directly |
| [0012](0012-settings-and-shortcuts.md) | Settings use typed keys, row-level search and one shortcut list; onboarding and Review Your Setup guide choices from local evidence |
| [0013](0013-appearance-and-shelf-position.md) | Pesto's mark is the Basil jar, four themes own solid and dark grounds with opaque dark cards, and Liquid Glass is an optional shelf surface |
| [0014](0014-shelf-suggestions.md) | Shelf suggestions offer shortcuts, free idle keys and suggest snippets on device without moving cards, and declined offers back off once |
| [0015](0015-cards-colors-and-menus.md) | Cards put content first with one foot line, ten clip colors, and one unified menu order across Mac and iOS |
| [0016](0016-smart-snippets-and-clip-editing.md) | Smart snippets expand fill-in questions at paste time, and clips and snippets edit in place in one layout on Mac and iOS |
| [0017](0017-multi-device-sync.md) | Multi-device sync uses encrypted, signed per-device logs in a chosen folder, hardened pairing by code or eight words, and a verified read-only device list |
| [0018](0018-post-quantum-sync-and-inbox.md) | Post-quantum hybrid key exchange and signatures protect sync and the iOS inbox on OS 26+ with strict downgrade refusal |
| [0019](0019-sandboxed-media-and-decoding-isolation.md) | Dual sandboxed macOS XPC helpers isolate remote media and untrusted local decoding, and iOS bounds all in-sandbox decodes |
| [0020](0020-ios-platform-architecture-and-locks.md) | Pesto for iPhone and iPad shares one PestoCore dynamic framework from iOS 18+, captures explicitly, and matches the Mac's History Lock and covers |
| [0021](0021-ios-share-extension-sealed-inbox.md) | The iOS share and keyboard extensions seal items into an HPKE app-group inbox and never hold the history key; Shortcuts never hand out secrets |
| [0022](0022-ios-quick-insert-autofill-and-keyboard.md) | AutoFill and an optional iOS keyboard read a sealed quick-insert set with sidecar thumbnails, on-device Ask, and opt-in copy saving |
| [0023](0023-recent-clips-and-lock-screen-widgets.md) | Recent Clips and Lock Screen widgets read only a sealed per-extension snapshot, kept only while installed, with Mac widgets gated on dual provisioning profiles |

## Template

```
# NNNN. Title as a statement of the decision

Status: Accepted

## Context
## Decision
## Consequences
## Docs affected
```
