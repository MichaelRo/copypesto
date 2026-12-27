# Core/Sync — notes

The sync file format and keys (ADR 0017), pure CryptoKit and value types: stamps, records, segments, vault, head, manifest, pairing,
key stores. No SwiftData, no Storage types, no networking (`SyncNetworkScanTests`; `Sync` may import only `Crypto` and `Runtime`, ADR 0007, `CoreDirectoryCycleTests`). Everything that
touches the store lives in `Core/Storage/Sync/` (journal, outbox, `applySync`, `SyncFolderService`, `SyncController`). The user-facing side is
`Features/Settings/Sync*.swift`. Design and decisions: `decisions/0017-multi-device-sync.md`, `docs/sync-design.md`.

## High-risk zones

| Path | Blast radius |
|---|---|
| `SyncSegment.swift`, `SyncManifest.swift`, `SyncHighWater.swift` | The wire format; a change needs a version bump and a reader for the old one. Every byte is tested (flip, truncate, splice). |
| `SyncKey*.swift`, `SyncThisDeviceKeys.swift`, `SyncKeychain.swift` | Where the sync key lives; a change can strand a Mac outside its group. |
| `SyncStamp.swift` | The clock that decides every conflict; a stamp more than 7 days ahead is refused, never trusted. |
| `SequenceCounter.swift`, `DeviceIdentity.swift` | Device id (`unknown` refuses to start sync) and the sort tie-breaker. |

## Key invariants

- **The two-process sync tests register a termination handler before launching each peer.** Calling `Process.waitUntilExit()` on a Swift Testing worker can stall after the child has exited. The handler signals a bounded wait so cleanup can finish.

- **A clip's secret verdict is in `SyncCuration.sensitivity` (ADR 0003).** The receiver adds it and never removes one (a record without it never unmasks); it reads an unknown value as `markedSecret`; it teaches no learned rule. A credential never carries one.

- **A Mac's app catalog (`apps.pestoapps`, ADR 0017) is the one place an app's icon travels.** A new record kind would make an older device refuse the whole segment (`SyncRecord.parse`), so additions to what a clip says go in optional fields of `SyncItemRecord`, and anything per app in that file.

- **Wall-clock timestamps drift across devices.** Sort by `(timestamp, sequenceNumber, deviceID)`, not by `timestamp` alone.

- **Slices crash CryptoKit and HPKE** when `startIndex` is not zero: copy with `Data(...)` before sealing, opening or indexing.
- **A record is matched by id first, then by its plain SHA-256** (ADR 0016): a clip held here under the record's id is that clip whatever its text; a record whose id is unknown here is the clip with the same text. A deletion is a tombstone by id and hash (by id alone while another clip still holds the text), and only the same id's tombstone is removed by a re-copy. Clear History sends the same tombstones marked `cleared` (`recordClearedTombstones`): a clip pinned or filed on the receiving device stays and is stamped again, unless its pin is no newer than `clearedEdit`, and a backup may bring a cleared clip back. Clearing on lock or quit, retention and Clear Everything stay local.
- **A clip has two stamps** (ADR 0017): `changeClock` (any change, a re-copy included) decides whether a deletion came later; `editClock` (`ItemMetadata.editedClock`, sent as `SyncItemRecord.edited`) decides whose text, pin, title, note, tags and collection stay. A change to what a record says goes through `stampIfChanged` or `stampEdit`, and a clip kept against a deletion through `stampKept`, never a bare `changeClock =`. Concurrent text edits carry bounded causal vectors (`SyncVersionVector`, `maxEntries = 32`) in optional `textEdited`/`textVersions` fields; concurrent edits preserve the losing text as one deterministic conflict copy (`SyncVersionVector.conflictCopyID(originalID:losingEdit:)`), emitted only by the losing author (single-emitter rule), while concurrent `userNote` edits (`noteEdited`/`noteVersions`) merge deterministically in place.
- **Same-key reinstall retirement** (ADR 0017): if a reinstalled device keeps its Keychain device keys under a new `deviceID`, `SyncFolderService.retirePreviousInstallsIfReady` retires the older same-key record only after its entire log and `head.pestohead` are ingested with no gaps and no newer activity, adopting and flushing its clips before writing a signed `left/<oldID>` marker and removing `devices/<oldID>/`. When Keychain keys were wiped too, `SyncDeviceEntry.footer(_:hasDuplicateName:)` explains how to clear the duplicate via Reset Sync.
- **A deletion names a text only through `mayNameItsText`**, and `keepClearedClip` stamps only a clip that was sent or received.
- **A deleted picture may be known by a folded ID.** A hash-bearing deletion can identify the local keeper by its sealed alias list even when the bytes differ. Remember the removed IDs locally so old logs cannot replay the keeper. An ID-only withdrawal does not follow aliases.
- **A snapshot is a segment whose manifest says so** (`snapshot`): a reader that is behind applies it despite the gap. Compaction (`SyncFolderService+Compaction.swift`) re-sends only what this Mac last wrote, never what it received.
- **A segment the Mac refuses is not recorded as read**: it is read again once the cause (a key, a clock, a damaged file) is fixed.
- **A clip with no stamp never leaves.** The journal stamps only while sync is on, so the history from before needs a stamp: a joining or new-epoch device restamps everything (`.notFrom`), the device that makes the group restamps at `turnOn`, and an announced device stamps whatever is still unstamped once per store (`.unstamped`, remembered in `SyncHighWater.sentUnstampedHistory`), which repairs a first device that made its group before `turnOn` did. Only once: a clip copied during Pause Sync stays on the device, and a received clip (`syncOrigin`) is never stamped as this device's. Ending this device's judgment of a received clip stamps only when the verdict adds what a record carries (a secret, a cover): a stamp for the reading alone outranked the sender's later edit (`SyncReceivedJudgmentTests`).
- **A small file in the folder (vault, device record, identity, grant, join request, app catalog) is read through `SyncSmallFile`, never `Data(contentsOf:)`** (ADR 0017, `SyncSmallFileScanTests`): the folder is untrusted and a planted multi-gigabyte file would be loaded whole. A tombstone carries no hash of a clip that holds a secret.
- **Where the folder comes from is a `SyncFolderSource`** (`Core/Storage/Sync`): the Mac passes a path, the iOS app a
  `BookmarkedSyncFolder` (the picked folder as a security-scoped bookmark in `Setting.syncFolderBookmark`, held open
  from `resolve` or `choose` to `relinquish`, in balance). `SyncController` only ever sees the URL. A stale bookmark
  that still opens the folder is made again and stored (Apple's pattern); one that does not, or an unresolvable one,
  is a repair ("Choose the folder again"), never a state that reads as working. The iOS `SyncFolderWatcher` registers
  and removes itself on a dedicated serial queue (never `presentedItemOperationQueue`, which deadlocks against
  concurrent `NSFileCoordinator` writes), and `SyncFolderService.deinit` cancels tasks, removes the save observer and
  calls `watcher?.stop()` so presenters never leak.
- **An iPhone's folder is held per holder** (`MobileSync.Holder`: the app in front, a background refresh) and let go
  when the last one is done; `SyncFolderService.stop()` cancels the pass in flight, and `applySync` checks for
  cancellation between records, so a pass never runs on after the security scope ended.
- **Sync wording takes a `SyncDeviceKind`**: a Mac reads the sentences it always had (`SyncCopyTests` pins them); an
  iPhone or iPad names itself and calls the others devices. A new sync sentence takes the kind too.
- **A pairing code carries no key and lives only in memory** (`SyncPairingOffer`, ADR 0017): a fingerprint of the
  shower's keys and a one-time secret, five minutes, one use. Only a tag that verifies under the live code opens the
  one-tap path; an untagged request stays on the words, neither a tagged request nor one addressed to no one (Flow B) is
  ever offered to the word flow, and a bad tag is ignored, never counted (a cap let planted files hide the real request). Flow A tags
  the request, Flow B the grant. `pairingTag` is optional and absent from untagged bytes; never give it a default.
- **Devices in This Sync lists only what this device verified** (ADR 0017): a device record that opened under the
  current key, pinned in `SyncHighWater.pins` so a hidden device stays listed as vanished; kind and "added by" only from
  `about.pestoinfo` opened under that record's keys. Never list from `identity.pestokey`, a join request or an older
  epoch. `SyncDeviceRecord` gets no field (an older reader would refuse it); a new detail goes in `SyncDeviceAbout`.
- **A Mac keeps the group and epoch it joined** (`SyncHighWater.vaultFloor`, ADR 0017): `open(preferring:)` ignores a vault planted beside the real one, and an older epoch or another group is refused. Leave Sync and a folder change clear the floor (they reset the high-water state); Reset Sync resets only the marks (`resetMarks`), never the floor. The pairing words are eight and stretched; change the derivation and the fixed vector in `SyncFormatTests` fails on purpose.
