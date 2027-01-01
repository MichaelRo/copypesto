# 0017. Multi-device sync uses encrypted, signed per-device logs in a chosen folder, hardened pairing by code or eight words, and a verified read-only device list

Status: Accepted

## Context
Backups (ADR 0010) restore a point-in-time archive; they do not keep multiple Macs, iPhones and iPads in step. Sync
must keep the history key strictly this-device-only (ADR 0002), use zero Pesto servers or new network endpoints
(ADR 0005), treat the sync folder (iCloud Drive, Dropbox or any synced folder) as untrusted eventually consistent
storage, keep secrets masked and opt-in (ADR 0003), and provide trustworthy pairing and device visibility without
exposing an attackable device-management surface.

## Decision
**One-writer folder layout (`Pesto Sync/`, `Core/Sync` with zero networking APIs, `SyncNetworkScanTests`).**
- `vault-<epoch>.pestosync` (starting at `vault-1.pestosync`, incrementing on Reset Sync): written once per epoch by
  the creator (magic, version, 16-byte vault id, `HMAC(syncKey, "pesto.sync.check.v1" | vault id | epoch)`, signed).
- `left/<device id>`: root-level signed departure marker written on Leave Sync.
- `devices/<device id>/` (random device id, strictly `[A-Za-z0-9][A-Za-z0-9_-]*`, ≤ 64 bytes, never a path traversal):
  - `device.pestodev`: sealed under sync key, signed (device id, name, Ed25519 + ML-DSA-65 signing keys, X25519 + X-Wing
    agreement keys, epoch, `createdAt`; ADR 0018).
  - `about.pestoinfo`: sealed under epoch sync key (AAD: group, epoch, device id), signed over exact bytes (device kind,
    who this device allowed and when).
  - `log/<first seq>-<last seq>.pestolog`: immutable segments written `.partial` → renamed; compacted past 100 segments
    into a new `.pestolog` segment whose signed manifest sets `snapshot: true`.
  - `blobs/<HMAC(HKDF(syncKey, "pesto.sync.blobname.v1"), plain SHA-256)>.pestoblob`: immutable payloads > 256 KB.
  - `apps.pestoapps` (`SyncAppCatalog`, written by Macs only, up to 128 newest apps, ≤ 8 KB PNG icons, sealed and signed;
    read into `SourceAppCatalogStore` on iOS, max 256 apps, cleared by Clear History; ADR 0013).
  - `head.pestohead`: signed cursor file for this device.
- Foreign files and provider conflict copies are ignored. Undownloaded cloud placeholders (`SF_DATALESS` on any
  provider, `SyncFileAvailability`) are requested in background and skipped until hydrated.

**Cryptographic framing, merge & trust hardening.**
- **Per-file subkeys & signatures:** `HKDF(syncKey, salt: file id, info: "pesto.sync.file.v1")`, chunk AAD
  `SHA256(magic | file id) | index | isManifest`. Every manifest chains the previous manifest hash, chunk tags digest,
  epoch and sequence range, and is signed by the device's own key (`SyncTrust.deviceKeyIDs` enforces signer == device;
  hybrid Ed25519 + ML-DSA-65 on OS 26+, ADR 0018).
- **Small-file cap (`SyncSmallFile`, `SyncSmallFileScanTests`):** refuses non-regular files (FIFO/pipe hang) and any
  vault, device, identity, grant, join request, about or app-catalog file > 1 MiB before reading.
- **Sealed high-water marks & vault floor (`SyncHighWater.vaultFloor`):** each device pins the joined group id, highest
  epoch, per-peer sequence/chain hash, and verified peers. Hidden newer vaults (epoch rollback), swapped groups, forks,
  broken chains, bad signatures and timestamps > 7 days ahead are refused.
- **Separate sync key & opt-in per device (`Setting.syncEnabled`, default `false`):** never auto-enabled; history key
  never syncs. Uses iCloud Keychain (`kSecAttrSynchronizable`, account `sync-key.<vault id>.<epoch>`) when profile-signed
  (`make release SYNC_PROFILE=…`, `scripts/check-sync-signing.sh`), or a this-device Keychain item joined manually.
  Turning off stops I/O; Leave Sync writes the signed `left/<device id>` departure marker, removes `devices/<device id>`,
  disables the journal, clears `SyncHighWater` and rotates `syncDeviceSerial`, without deleting keys (deleting a
  synchronizable iCloud Keychain sync key would remove it from other devices on the same Apple Account; only Reset Sync
  rotates the epoch key).
  On iOS, folder access is reference-counted per holder (foreground + background refresh), cancellation is checked
  between segments/records, and stale bookmarks renew automatically when resolvable.
- **Merge through `StorageService.ingest`:** hybrid logical clock `(wall ms, counter, device id)`. Matches by id first
  (remote text edits replace in place via `StorageService.replaceText` keeping local metadata/shortcuts, ADR 0016), then
  by plain SHA-256 content digest for independent copies. Only deletions a person made travel: `DeletionReason.user`,
  and Clear History (below); never retention, expiry, clearing on lock or quit, or Clear Everything;
  tombstones omit `plainHash` for unsynced secrets, credentials, and when another clip still holds the text (ADR 0016).
  Withdrawals name id only. Local echo guards are restored after sync inserts.
- **Clear History reaches the synced devices:** with sync on, `clearNonPinned(in:clearsSyncedDevices:)` writes an ordinary
  item tombstone, in the same save, for each cleared clip that was sent or received, so every released version obeys it.
  `SyncTombstoneRecord.cleared` (optional, ignored by older versions) marks it: a receiver keeps a clip that is pinned or
  in a collection there and sends it back, and a backup may still restore a cleared clip (ADR 0010). An older version
  that receives one removes the clip like any deletion. `SyncTombstoneRecord.clearedEdit` (optional) is the last edit the
  clearing device knew of: a receiver whose pin is no newer than that never read the unpinning, and drops the clip.
  Clips only the other device holds stay. A cutoff marker was
  rejected: older versions would refuse or silently ignore it, and it would delete clips the clearing device never saw.
- **A copy made again moves the clip on every device:** `SyncCuration.copiedAgainAt` (optional, newest wins) is written only
  for a local copy of something already in the history. Pasting stays private to the device.
- **A copy made again is not an edit:** it stamps the clip, so the clip outlives an older deletion, but
  `SyncItemRecord.edited` (optional, never later than the record) keeps the stamp of the last edit, and a receiver takes
  the words, pin, title, note, tags and collection only from the later edit. A device whose own edit the re-copying
  device had not read sends the clip again, and so does the re-copying device once it reads that edit, so a version
  that goes by the record's stamp alone gets the edit back.
- **A clip kept against a deletion is stated again** by the device that copied it again or keeps it pinned, because the
  devices that deleted it refuse the edits from before. Its content counts as said right after the deletion
  (`stampKept`), on the devices that take it back too, so an edit made elsewhere since still wins.
- **A deletion names only what it deletes:** an id once folded into the clip is left out when it is a clip of its own again.
- **The folder is chosen or in iCloud Drive, never made up:** `SyncFolderLocation` has no folder when neither exists; sync
  then does not turn on, and one that was on says *Folder Missing*. A screen names iCloud Drive only for a folder in it.
- **Asking for the key names one device:** with several in the folder the person picks one, since the words and the request
  are made for that device's keys.
- **Secrets & tighten-only privacy (ADR 0003):** secrets stay local unless "Also sync clips with secrets" is enabled;
  credentials (`credential`) and clips > 10 MB never sync. `SyncCuration.sensitivity` travels when secrets sync;
  receivers only tighten and map unknown categories to `markedSecret`. Sync never uncovers `alwaysCovered`, never
  teaches learned rules, and Strict filtering refusals advance the cursor without emitting peer deletions.

**Three ways to join (when not using iCloud Keychain) & Reset Sync.**
1. **Recovery key:** 256-bit sync key in base32 with 2-byte checksum behind fresh authentication (ADR 0003).
2. **Eight stretched pairing words (`SyncPairingCode`):** 80 bits via PBKDF2-HMAC-SHA256 (600,000 iterations) over
   vault id and sorted public keys (`v2` includes PQ keys, ADR 0018); join requests expire after 24 h; grant keys are
   verified with `SyncVault.accepts` before saving; sync key transfers via HPKE grant (X-Wing v2 on OS 26+, ADR 0018).
3. **One-time QR pairing code (`SyncPairingOffer`, `PESTO-PAIR:1:`):** carries zero key — only version, role, group id,
   key fingerprint, 32-byte in-memory random secret (5-minute lifetime, never written to disk/logs, ended by Cancel/Lock/
   Leave/Reset/backgrounding), expiry and device id. Proved via HKDF+HMAC-SHA256 `pairingTag` inside the signed request
   (Flow A: member shows, iPhone/iPad scans) or signed grant (Flow B: joiner shows, enrolled iPhone/iPad scans). Two
   scanners cancel the code; bad tags are silently ignored without rate-cap DoS; tagged requests never fall back to
   words; drawn only after Show and covered during screen sharing.
- **Reset Sync (`ProtectedAction`):** generates a fresh sync key and new epoch (`vault-<epoch>.pestosync`), drops old
  `.pestogrant` files, and is the sole action to rotate access (must be paired with removing a lost device from Apple ID
  when using iCloud Keychain).

**Read-only verified device list ("Devices in This Sync").**
- Lists only devices whose `device.pestodev` opened under the current epoch key and verified its signature (never
  `identity.pestokey`, join requests or old epochs).
- Verified devices are pinned in sealed high-water storage; if a device's files disappear without a signed Leave Sync
  marker, it stays listed as "No changes received since <date>" (making provider hiding visible). "Added by <name>"
  comes only from verified `about.pestoinfo`. Never shows device ids, fingerprints, "Online"/"Connected", or a Remove
  button (per-device removal requires a future rekey ADR).

- **Concurrent text and note edits:** Optional `textEdited`/`textVersions` fields on `SyncItemRecord` and
  `noteEdited`/`noteVersions` on `SyncCuration` carry bounded causal version vectors (`SyncVersionVector`,
  `maxEntries = 32`), stored locally inside sealed `ItemMetadata` so older builds remain compatible. When two devices
  edit the same clip's text concurrently (`SyncVersionVector.compare == .concurrent`), the higher `textEdited` stamp
  wins the original clip while the losing text is preserved as one deterministic conflict copy whose UUID is derived
  from `(originalID, losingEdit)`. Only the device that authored `losingEdit` emits the conflict copy into its own log
  (single-emitter rule); peers materialize it locally with `syncDirty = false` under `losingEdit`, honoring tombstones
  and preserving `alwaysCovered`, `isNSFW`, `sensitivity`, and collection membership. Concurrent `userNote` edits merge
  deterministically in place (`SyncVersionVector.mergeNotes`).
- **Same-key reinstall retirement:** When a reinstalled device retains its Keychain device keys under a new `deviceID`,
  `SyncFolderService.retirePreviousInstallsIfReady` retires the older same-key record only after its entire log and
  `head.pestohead` have been ingested with no gaps and no activity after the new install's `createdAt`: it adopts the
  old install's clips, flushes them to its own log, writes a signed `left/<oldID>` departure marker, and removes
  `devices/<oldID>/`. When Keychain keys were also wiped, no departure is forged; `SyncDeviceEntry.footer` surfaces a
  contextual Reset Sync hint whenever two entries share a name.
- **A device without the history key starts fresh (`SyncFreshStart`):** an iCloud backup, a transfer or Migration Assistant
  carries the preferences (`deviceID` included) and the sealed marks to a new device but not its keys. Discarding the unreadable
  history there, or a first launch that finds sync's state and no key, removes the marks, takes a new `deviceID` and
  turns sync off, so the person joins again as a new device.
  The old device's folder is never touched: it may still be in use, and one log must have one writer.

## Consequences
- The folder provider sees only existence of sync, device count, file sizes and timing — never clip content, names or
  deduped blob identity.
- A compromised enrolled member holding the sync key can still write arbitrary clips; per-device key pinning on first
  sight within an epoch is enforced by `SyncHighWater.pins` and `SyncGroup.trust(pinnedKeys:)` (ADR 0018), while
  per-device removal without rotating the group key remains future work.
- Tests: `SyncFormatTests`, `SyncMergeTests`, `SyncSmallFileTests`, `SyncSmallFileScanTests`, `SyncFolderServiceTests`,
  `SyncControllerTests`, `SyncFileAvailabilityTests`, `SyncTextEditTests`, `SyncCancellationTests`,
  `SyncFolderBookmarkTests`, `SyncPairingOfferTests`, `SyncPairingCodeControllerTests`, `SyncPairingCodeGuardTests`,
  `SyncPairingCodeTimingTests`, `SyncDeviceListTests`, `SyncNetworkScanTests`, `SyncCaptureMethodTests`,
  `SyncClearHistoryTests`, `SyncCopiedAtTests`, `SyncFolderLocationTests`, `SyncApproverTests`,
  `SyncEditConflictTests`, `SyncReinstallRetirementTests`.

## Docs affected
`AGENTS.md` (security invariant 2, sync pitfall), `Sources/Core/Sync/CLAUDE.md`, `docs/sync-design.md`,
`docs/guide/privacy-and-security.md`, `docs/guide/settings.md`, `docs/guide/faq.md`, `docs/feature-reference.md`, `README.md`.
