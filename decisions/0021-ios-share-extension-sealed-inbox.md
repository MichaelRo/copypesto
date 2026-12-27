# 0021. The iOS share and keyboard extensions seal items into an HPKE app-group inbox and never hold the history key; Shortcuts never hand out secrets

Status: Accepted

## Context
The iOS Share extension (`PestoShare`) and optional keyboard (`PestoKeyboard`, ADR 0022) run in separate sandboxed
processes with tight memory limits and untrusted external host apps. Giving an extension the per-install history key or
direct SQLite access to SwiftData would expose the entire clipboard history to extension processes and violate the
single-process store invariant (ADRs 0002, 0011).

## Decision
**HPKE-sealed app-group inbox (`group.net.copypesto.pesto`, `AppIdentity.appGroupID`).**
- **Keys (`InboxKeyStore`):** the main app holds a this-device-only Keychain key pair (`AppIdentity.inboxKeyAccount`,
  `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`, never synchronized; plus companion post-quantum X-Wing key
  `net.copypesto.pesto.inboxPQKey` on iOS 26+, ADR 0018). On foreground activation, `SharedInbox.publish` publishes only
  the public key(s) as `inbox-key.pestokey` in the app group (idempotent; repaired if missing/damaged).
- **One-way sealing by extensions (`InboxEnvelope`):** `PestoShare` (choosing picture > link > text via
  `SharedContentChoice`, preserving GIFs over stills) and `PestoKeyboard` (when saving copies, ADR 0022) seal each item
  to the published public key using HPKE — **v2 X-Wing (`XWingMLKEM768X25519_SHA256_AES_GCM_256`, context
  `pesto.inbox.v2`)** on iOS 26+ with **v1 X25519 (`Curve25519_SHA256_ChachaPoly`)** fallback on iOS 18 (ADR 0018) —
  and write `<uuid>.pestoinbox` atomically with `completeFileProtection` into `inbox/`. Extensions never open SwiftData,
  never hold the history key and never hold the inbox private key. Without a published public key, saving is refused
  ("Open Pesto once first").
- **Format & bounds (`InboxPolicy`):** header `PESTOINB`, version byte (`1` or `2`), 16-byte key id and encapsulated
  key bound as AAD; payload carries version (`1`–`4`), timestamp, type identifier, optional source URL, optional target
  manual `collectionID` (`v4`, only written when the person picked a collection in the Share Sheet), and data. Accepted
  types (checked on seal and open): UTF-8 text/links (`≤ 10 MB`), supported raster image formats (`≤ 20 MB`, else
  ImageIO-downsampled to 2,560 px PNG or refused), PDFs (`com.adobe.pdf`, `≤ 10 MB`) and file URLs (`public.file-url`,
  `≤ 10 MB`); capped at 50 pending files and 200 MB.
- **Sealed manual collection list (`share-collections.pestoshare`, `ShareCollectionsSnapshot`):** while unlocked, the
  main app writes a tiny sealed list (`PESTOSHR`, 64 KB cap, up to 100 unlocked manual collections — ID, name, symbol,
  color, **zero clips and zero locked or smart collections**) under a dedicated key (`AppIdentity.shareKeyAccount`) in a
  dedicated Keychain access group (`$(AppIdentifierPrefix)net.copypesto.pesto.share`) held only by the main app and
  `PestoShare`. History Lock, Clear History, and Clear Everything remove the file immediately. `PestoShare` still never
  touches the history key, SwiftData, or any clip content.
- **Drain on activation (`InboxDrain`):** when the main app becomes active (and history is unlocked), each `.pestoinbox`
  file opens under the app's private key and routes through `StorageService.ingest` (applying size bounds, secret scan,
  masking, sealing, target unlocked manual collection validation, and sync), then deletes the file. Corrupt, wrong-key,
  truncated or refused files are deleted and counted; transient store-save failures retry up to 7 days. Draining is
  idempotent.

**iOS Shortcuts (`AddToPestoIntent`, `SearchPestoIntent`, `ClipEntity`, `PestoMobileShortcuts`).**
- Run in the main app process. `AddToPestoIntent` ingests directly.
- Search and entity queries filter strictly through `ShortcutClipSearch.isOffered` (taking `locked: Set<UUID>` with no
  default, ADR 0003): never returns secrets (neither text, mask nor id), pending clips, content-filter-covered clips,
  locked-collection clips or anything while History Lock is active.

## Consequences
- Plaintext shared or keyboard-saved items never sit on disk outside the sealed SwiftData store; compromise of the app
  group yields only ciphertext sealed to the main app's private key.
- A share before first launch is refused; losing the inbox private key makes queued inbox files unreadable and they are
  removed and counted on next drain.
- Tests: `SharedInboxTests`, `InboxPostQuantumTests`, `InboxDrainTests`, `ShortcutClipSearchTests`, `EntitlementsTests`.

## Docs affected
`AGENTS.md` (security invariant 2, Mobile paragraph), `Sources/Mobile/CLAUDE.md`, `docs/guide/privacy-and-security.md`,
`docs/testing.md`.
