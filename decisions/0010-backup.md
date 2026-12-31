# 0010. Backups are encrypted, chunk-authenticated `.pestobackup` files with strong passphrases, guarded auto-backup on Mac and manual Files backup on iOS

Status: Accepted

## Context
The on-disk history key is per-install and this-device-only (ADR 0002), so an OS backup or new device cannot open an old
store. Sync (ADR 0017) is not a backup: a deletion on one device deletes everywhere and requires a second device. People
need a portable, provider-agnostic encrypted backup (iCloud Drive, Dropbox, local disk) with zero server and zero new
network endpoints (ADR 0005), tamper detection, low restore memory, strong offline-guessing resistance, and protection
against overwriting a good backup with a damaged or shrunken history.

## Decision
**Keys & strong passphrases.**
- Each device holds a random 256-bit `BackupKey` in a this-device Keychain item (`BackupKeyStore`, login Keychain on
  Mac, data protection Keychain on iOS).
- Each `.pestobackup` file wraps `BackupKey` under a key derived from a passphrase via PBKDF2-HMAC-SHA256 (600,000
  iterations, random 16-byte salt; KDF id and cost recorded in the header for future agility). Alternatively, a
  recovery-key-only backup wraps the header under a discarded random value so only the printable base32+2-byte-checksum
  recovery key opens it. Empty passphrases are forbidden.
- **Strong passphrases only (`PassphraseStrength`):** minimum 12 characters; rejects common words/names inside a word,
  runs > 4 sequential characters (`abcde`, `54321`), fewer than 8 distinct characters, and ≥ 4 words where half or more
  repeat. Only `strong` is accepted (`isAcceptable`: 4+ words, or 20+ chars, or 14+ chars with 3 character classes);
  existing headers remain valid until changed.
- Showing a recovery key — and re-enabling a recovery-key-only backup on Mac or iOS once a key exists — requires fresh
  authentication (`requireFresh`, ADR 0003); copying it uses protected write (concealed on Mac; `localOnly` + 120 s on
  iOS). Setup requires confirming the recovery key was saved.

**Version 1 file format (`BackupFile`) & exported UTI (`net.copypesto.pesto.backup`, `.pestobackup`).**
- Header (`PSTOBKUP`, version, KDF id/iterations, salt, wrap nonce, wrapped key, key check), followed by a file-id block
  (`PSTOFILE` + 16 random bytes), then length-prefixed AES-GCM-256 chunks ending with a manifest chunk (record count,
  monotonic per-device sequence, device id, creation time).
- Every chunk's AAD is `SHA256(header | file id)` plus chunk index and an `isManifest` flag, preventing header
  tampering, reordering, truncation, duplication or cross-file chunk splicing even when automatic backups reuse a header.
- Records carry items (with curation, `copiedAt`, `collectionOrder`, plain SHA-256 content digest, optional `isRemote`),
  collections, user tombstones (`DeletionReason.user` only, 1-year lifetime; never retention/wipe deletions, nor the
  tombstones Clear History writes for sync, so a backup can still bring cleared clips back, ADR 0017), and on Mac
  a kind-4 settings record (never History Lock, screen-share blur, exclusions, link previews, per-Mac window/onboarding
  state, or backup/sync bookkeeping; validated per setting; destructive/shorter-retention settings held back behind
  explicit opt-in on restore). Clips over 10 MB and password-manager credentials are always excluded; secrets are
  excluded unless opted in.

**Two-pass verified restore (`BackupFile.verify` → `StorageService.restore`).**
- Pass 1 opens one file descriptor (read via `pread` to avoid `FileHandle` memory bloat), authenticates the header,
  every chunk and the manifest count without modifying the store, and previews additions, duplicates and deletions
  (`StorageService.previewRestore`, older-backup warning).
- Pass 2 applies tombstones, then collections, then ingests each clip through `StorageService.ingest` (re-authenticating
  every chunk so sealing, masking and deduplication apply; idempotent on re-restore). Any `.pestobackup` restores on
  either Mac or iOS (iOS ignores Mac settings records and says so).
- On Mac, opening a `.pestobackup` file from Finder fills in the restore sheet (`AppState.pendingRestoreFile`) and
  nothing more: the History Lock's authentication, the secret, the preview and Restore stay the person's. During launch
  the file waits, and the lost-key window takes it if that is what launch shows.

**Mac automatic backup (`AutoBackupService`) & shrink guard (`AutoBackupGuard`).**
- One file per Mac (`Pesto Backup – <Mac name> (<8-char device id>).pestobackup`, default folder iCloud Drive `Pesto`),
  kept current automatically by default (5 min debounce, at most once/hour), written to `.partial` and swapped atomically
  after manifest and guard pass, retaining `<name>.previous.pestobackup`. Changing folders writes to the new folder
  before updating the remembered path.
- `AutoBackupGuard` refuses replacement if the store is in-memory, the existing file belongs to another key, any blob
  fails decryption (`BackupExportSummary.unreadableIDs`), the user kept the backup after Clear Everything, or clip count
  falls below half the high-water baseline (histories < 10 clips exempt; baseline drops only on confirmed replace or
  deliberate retention/clear removals, here or on a synced device).
- Clear Everything with *Delete Backup* forgets the last backup's date, and says so when the file could not be deleted.

**iOS manual backup (`ManualBackupWriter`).**
- By hand only via Settings → Data → Backup (*Back Up Now…* / *Restore from Backup…*): no schedule and no remembered
  folder bookmark. Writes `.partial` inside the temporary share folder (`ShareFile.reserve`, wiped on lock/clear/launch),
  exports via `UIDocumentPickerViewController(forExporting:asCopy:)`, and advances sequence only when Files completes.
  Restore coordinates iCloud Drive downloads via `fileImporter` under a background-task hold.
- *Pesto can't unlock your history* offers the same restore (`MobileAppState+KeyRecovery`): the backup is opened and
  confirmed first, only then are the unreadable clips removed and the backup restored in their place.

## Consequences
- Tampered or truncated files fail authentication before touching local data; offline passphrase guessing pays 600,000
  PBKDF2 rounds against a strong passphrase or fails entirely against a 256-bit recovery key.
- Losing both the device Keychain key and the recovery key/passphrase permanently loses the backup.
- Tests: `BackupFileTests`, `BackupKeyTests`, `PassphraseStrengthTests`, `BackupRoundTripTests`, `VerifiedBackupTests`,
  `TombstoneTests`, `BackupVerifyMemoryTests`, `AutoBackupGuardTests`, `AutoBackupTests`, `ManualBackupWriterTests`,
  `BackupFileTypeTests`, `MobileBackupTests`, `SettingsBackupSafetyTests`.

## Docs affected
`Sources/Core/Backup/CLAUDE.md`, `docs/guide/privacy-and-security.md`, `docs/guide/settings.md`, `docs/testing.md`,
`README.md`, `AGENTS.md`.
