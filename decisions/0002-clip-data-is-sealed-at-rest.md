# 0002. Clip data is sealed at rest and bound to its item, Clear Everything replaces the key, and the plaintext exceptions are listed

Status: Accepted

## Context
A clipboard history holds whatever a person copied, including things they would never write to disk on purpose. The
threats are another account on the same device, someone reading the disk or the database file, and a process that can
write the store but cannot use the Keychain. A process running as the same user on an unlocked Mac can ask the Keychain
for the key as Pesto does; that is not answered here. The history key is not Secure Enclave wrapped, and no document
says it is.

SwiftData cannot run `VACUUM` or set `secure_delete`, and a second SQLite connection would collide with Core Data's, so
deleting a row leaves its bytes in freed pages and the write-ahead log until they are reused
(`ClearEverythingResidueTests` measures this).

## Decision
**The install history key.** `BlobEncryption` uses AES-GCM-256 under a random per-install key, a generic-password item
in the login Keychain on Mac and the data protection Keychain on iOS (service `AppIdentity.keychainService`, account
`AppIdentity.blobKeyAccount`, `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`): never synchronizable, never leaves the
device, and never shared with any extension (ADRs 0021–0023). If the key is missing or does not open the history, Pesto
does not make a new one silently: it asks (`KeyLossChoice`) whether to quit, start empty, or start empty and open
restore. A new device cannot open an old store; encrypted backup (ADR 0010) and multi-device sync (ADR 0017) handle
transfer.

**macOS asks only after a button in Pesto, and at launch only about the clips' key (Mac; added 2026-12-27).** The login Keychain asks for the
person's password when an item was made by a copy of Pesto with another signature, and when it is locked. The question
came from the first read at launch, before any window, up to six times in a row, and a no could end in the offer to
delete the history. Now:
- macOS may not ask by itself, at launch or later. A read that would ask fails at once, unless it runs inside
  `KeychainQuestions.asking`, which only a press of a button leads to. A locked keychain is not touched at all: one call,
  even a lookup of an item that is not there, makes macOS refuse its unlock dialog to the process from then on (tried on
  macOS 15.7 and 26.6). Every call on the login keychain therefore goes through `KeychainQuestions`
  (`KeychainGateScanTests`).
- `HistoryKeyAccess` is what a silent look finds. Ready or absent: Pesto opens. Otherwise the Keychain page
  (`KeychainPageController`, stages in `KeyApproval`) says what macOS will ask and why; only its button leads to a
  dialog. A no keeps the page with *Try Again* and never offers to delete anything: a key that is there but cannot be
  read is `keychainUnavailable`, not a key that does not open the history.
- **A name proves nothing.** Another copy of Pesto, or another app, can store a key under any name. `HistoryKeyVault` tries
  every stored key (`blobKey`, `blobKey.2`, … newest first, then the old bundle ID's) on a few small clips and uses the
  one that opens them. *Start With Empty History* is offered only when every stored key was read and none does, and then
  makes a new key. Until that is settled no key is used and none is made (`waitForSettling`); reading never makes one.
- A yes for the history's key lasts. After *Allow* (not *Always Allow*) the key that opened the history is stored again as
  an item this copy of Pesto made and is read back before it is used.
- **A new install is never asked.** With no history on disk a key left by another copy opens nothing, so it is passed over
  (this copy could not delete it) and the new key takes the next name. A locked keychain is handled inside the welcome,
  when its button makes the key, or by itself once the keychain is unlocked.
- **Backup and sync never ask at launch.** Each item asks on its own, and several password dialogs in a row look like
  malware. A closed key leaves the feature paused (`BackupProblem.keyClosed`, `SyncStatus.keyClosed`), and the menu bar
  says so. *Resume Backup…*, *Resume Sync…* and the other buttons that need the key say first what macOS will ask, and how
  often (`FeatureKeys`), and only for a key that is read now, not one an earlier group or a reset left. After *Allow* the
  key holds until Pesto quits or the feature is turned off (`KeychainAnswers`); after *Always Allow* none is kept.
  Reading an item's name never asks.
- **No half-done step with a closed key.** *Leave Sync* changes nothing until the keys are open, because the other
  devices believe only a signed goodbye. *Turn Off Sync* works without a key. Clear Everything with *Delete Backup* asks
  for the key first, and says so when a file this key wrote stands under another Mac's name.
- **A question waits for silent reads under way** (`KeychainGate`): macOS has one switch for the process, and a read that
  began before the question could put up a dialog of its own.
- The page tells people to click *Always Allow*. With *Allow*, macOS can ask twice for one item: once for the item's list of
  apps and once for its signature list. This comes from Apple's published Security source; Apple's documentation does not
  describe it.
- The device ID lives in the preferences. An old Keychain item that only a password would open is passed over for a new ID:
  sync came after the move to the preferences, and a backup under an earlier ID is found by its name and key and carried
  on (`OwnBackupFiles.adoptEarlierName`).
- **Not done: copies of the backup and sync keys sealed under the history's key.** That would save those questions, but
  every release since 1.0.1 has one signature and never asks, and the history's key would then open backups and sync too.
- **Accepted: an app that can write to the person's Keychain can bring the page up.** With no history on disk, an item under
  a free name is passed over; with one, a key that opens nothing is skipped. Such an app could change the preferences as
  well, so nothing is gained by hiding from it.
- Clear Everything replaces the key in every numbered item and removes the old bundle ID's. An item macOS does not let
  Pesto change keeps the old key behind the person's password, and the new key gets a name above it.

**What is sealed and bound.** Each item is its own ciphertext with its item id and field name as associated data
(`BlobEncryption.associatedData`, `pesto.v2|<item id>|<field>`), so a ciphertext moved to another row or field does not
open:
- the clip's content, `ClipboardBlob.encryptedData` (`blob`);
- its preview, `previewCiphertext` (`preview`): every clip preview, including color values and masked secret previews
  (sealed since `previewEncryptionVersion = 3`, with older plaintext color/masked columns migrated once at launch and
  cleared). Text found in a picture (first 500 characters) is sealed too, after being scanned for secrets;
- custom title, note, tags, color mark (`mark`), linked page title and site name, text signature, pasted days,
  last-typed snippet fill-in values (ADR 0016), first-copy timestamp `copiedAt` (ADR 0007), `alwaysCovered`,
  `shownByChoice`, `isConcealedCopy` and `concealedSourceBundleID` flags (ADRs 0003, 0004), device-local iOS
  `CaptureMethod` (never synced or backed up), `PictureSignals` (screen capture / photo / transparency, ADR 0006), and
  `PictureFingerprint` (two SHA-256 digests ruling out lookalike PNGs without a full decode, never synced or backed up),
  all inside one JSON `ItemMetadata` in `metadataCiphertext` (`metadata`);
- the on-device search-by-meaning vector, `embeddingCiphertext` (`embedding`);
- link preview images, one sealed file per item (`LinkPreviewImageStore`, AAD `<item id>`), and the persisted link
  preview metadata cache (`LinkPreviewCache`, `link-previews/metadata-cache.sealed`, AES-GCM via `SealedFile`);
- recent search queries in `search-history.sealed` (`SearchHistoryStore`, AES-GCM under the history key via
  `SealedFile`, AAD `pesto.sealed-file:search-history.sealed`, mode `0600`), cleared by *Clear History* and
  *Clear Everything*, and never populated from programmatic searches (`pesto://` or widget links);
- a picture's full recognized text up to 100,000 UTF-8 bytes in its own sealed file (`RecognizedTextStore`,
  `recognized-text/<clip id>.bin`, AAD `pesto.v2|<id>|recognized-text`, mode `0600`), written only when the text is at
  least 500 characters and never for a picture that holds a secret; deleted with the clip and wiped by Clear Everything;
- learned sensitivity rules in `learned-sensitivity.sealed` (AES-GCM under the history key via `SealedFile`, AAD
  `pesto.sealed-file:learned-sensitivity.sealed`, mode `0600`, per device, never synced, backed up or put in the app
  group; ADR 0003);
- the duplicate fingerprint is an HMAC under a key derived from the install key (`ContentHash`), not a bare hash;
- a sync deletion tombstone (`DeletedItemTombstone`) never stores an unkeyed SHA-256 in the clear: lookups use its
  keyed HMAC (`keyedHash`, `ContentHash.stored`), and the plain SHA-256 needed for cross-device sync records is sealed
  under AES-GCM (`sealedPlainHash`, AAD `pesto.v2|<id>|tombstone`), with `Clear Everything` clearing stored tombstone
  hashes before key rotation.

Opened previews, metadata and vectors are cached in memory in `PreviewTextCache` and dropped when the history locks or
is cleared.

**Older rows convert at launch, once.** `StorageService.bindCiphertextToItems`, `sealItemMetadata`, `sealEmbeddings`
and `sealTombstoneHashes` run off the main actor in batches, versioned by `Setting` keys (`ciphertextBindingVersion`,
`metadataSealingVersion`, `embeddingSealingVersion`, `previewEncryptionVersion`, `tombstoneHashSealingVersion`). Each
decrypts the old form, seals and verifies the new one before replacing the row. `ClipboardBlob.aadBound` and
`ClipboardItem.previewAADBound` mark bound rows; legacy rows without the flag open with no associated data.

**A number is not a color.** Even though color previews are now sealed in `previewCiphertext`, color classification
remains strict (`ContentClassifier`): a bare hex string needs both a letter A–F and a digit; `#` with three differing
digits (`#178`, `#404`) is a reference number, not a color; `rgb()`, `rgba()`, `hsl()`, `hsla()`, CSS Color 4
(`oklch()`, `oklab()`, `hwb()`, `color(srgb|srgb-linear|display-p3 ...)`) and `cmyk(C%, M%, Y%, K%)` (`%` mandatory)
count only when `ColorLiteralParser.color(fromWholeString:)` reads the whole trimmed text. `ColorPreviewPolicy` keeps
the strict color check so storage code never relies on `.color` alone (`ColorClearTextGateTests`).

**Spotlight.** Pesto indexes nothing. First launch removes any index an older version left (`SpotlightCleanup`).

**Clear Everything replaces the key.** `StorageService.clearEverything` deletes rows, sidecar files, learned rules and
caches, then replaces the install key in place (`BlobEncryption.rotateKey`: `SecItemUpdate` to keep its access list,
`SecItemAdd` if absent), rendering bytes left in SQLite freed pages unreadable. Items of this install with a lower
number are overwritten with the new key too, where macOS lets this copy change them. Rows go first so a crash in between
leaves no orphaned ciphertext. Test and UI-test launches keep a fixed session key (`StorageEnvironment.keyRotator`).
Backups and sync use separate keys and are unaffected (ADRs 0010, 0017).

## Consequences
**Left in the clear, on purpose** (matching the privacy guide): the source app and its dominant color hex
(`sourceDominantColorHex`), timestamps, size and pixel dimensions, kind, pin state, paste count, collection id, expiry,
shortcut slot, character length, code language, sensitivity/filter/remote flags, the category of a secret (not its
masked preview), a coarse 8×8 perceptual hash of each picture, and collection names, icons and smart rules. Plus one
file on Mac: `last-item.json` in
the support folder, owner-only (`0600`), holding the preview, kind, time and source app of the latest non-secret,
unlocked, uncovered clip for the `pesto` CLI and AppleScript (ADR 0011), cleared by the History Lock, delete and wipe.
- Nothing can filter by title, note, tag or vector inside SQLite; search and smart collections filter in memory.
- Anyone who can read the user's login Keychain can read the key. Old Time Machine or APFS snapshots of the Keychain
  retain old keys.
- `PictureFingerprint` only rules lookalike PNGs out (same `reading`, different `pixels`) and never declares a
  duplicate; non-matching or non-PNG candidates fall back to full `pixelDigest` comparison (ADR 0006).
- Tests: `OnDiskEncryptionTests`, `CiphertextBindingTests`, `ItemMetadataEncryptionTests`, `EmbeddingEncryptionTests`,
  `ColorClearTextGateTests`, `StorageRepairTests`, `SpotlightCleanupTests`, `HistoryLockGateTests`,
  `ClearEverythingResidueTests`, `RecognizedTextTests`, `RecognizedTextIngestTests`, `PictureFingerprintTests`,
  `LookalikeDedupeTests`, `SyncCaptureMethodTests`, `KeyApprovalTests`, `HistoryKeyVaultTests`, `HistoryKeychainTests`, `KeychainPermissionTests`, `KeychainPageTests`, `KeychainGateScanTests`,
  `StorageDeviceIDTests`.

## Docs affected
`docs/guide/privacy-and-security.md`, `docs/guide/getting-started.md`, `docs/guide/troubleshooting.md`, `docs/guide/faq.md`, `Sources/Core/Storage/CLAUDE.md`, `Sources/Core/Pasteboard/CLAUDE.md`, `AGENTS.md` (security invariant 2).
