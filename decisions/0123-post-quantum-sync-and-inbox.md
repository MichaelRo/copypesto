# 0123. Post-quantum hybrid key exchange and signatures for sync and the iOS inbox

Status: Accepted

## Context
Pesto encrypts clip history, backups, and synced clip data with AES-256-GCM, SHA-256, HKDF-SHA256, HMAC-SHA256, and PBKDF2-HMAC-SHA256, which retain 128-bit or better security against quantum computers (Grover's algorithm). However, the two asymmetric envelopes in Pesto used classical Curve25519 alone:

1. **Sync pairing grants (`SyncGrant`, ADR 0018):** An approving device seals the sync key to a joining device with HPKE `Curve25519_SHA256_ChachaPoly`. The grant sits in an untrusted sync folder (such as iCloud Drive), exposing it to "harvest now, decrypt later" attacks if the folder is copied today and decrypted by a future quantum computer.
2. **The iOS Share and Keyboard inbox (`InboxEnvelope`, ADR 0047):** Extensions seal items to the app's inbox key with HPKE `Curve25519_SHA256_ChachaPoly`.
3. **Sync signatures (`SyncDeviceKeys`):** Sync records, manifests, heads, vaults, catalogs, device details, and departure markers used Ed25519 alone.

Apple CryptoKit on macOS 26 and iOS/iPadOS 26 provides native FIPS 203/204 and IETF hybrid primitives: **X-Wing** (`XWingMLKEM768X25519`, HPKE suite `XWingMLKEM768X25519_SHA256_AES_GCM_256`) and **ML-DSA-65** (`MLDSA65`). Because Pesto deploys to macOS 15 and iOS/iPadOS 18 (ADR 0107), both protocols must interoperate with older OS releases while refusing silent downgrades between OS 26+ devices.

## Decision
- **X-Wing HPKE for Sync Grants (v2) and iOS Inbox (v2):**
  - On macOS 26 and iOS/iPadOS 26, each device generates a companion **X-Wing (`ML-KEM-768 + X25519`)** key pair for sync pairing and (on iOS) for the shared inbox.
  - `SyncGrant` v2 and `InboxEnvelope` v2 (`PESTOINB` version `2`) seal with `HPKE.Ciphersuite.XWingMLKEM768X25519_SHA256_AES_GCM_256` using distinct domain-separated `info` / associated-data contexts (`pesto.sync.grant.v2`, `pesto.inbox.v2`).
  - Devices running macOS 15 or iOS/iPadOS 18 fall back to v1 (`Curve25519_SHA256_ChachaPoly`).
- **Hybrid Ed25519 + ML-DSA-65 Sync Signatures:**
  - On macOS 26 and iOS/iPadOS 26, each device generates a companion **ML-DSA-65** signing key (NIST Level 3, matching ML-KEM-768's Level 3 in X-Wing).
  - All signed sync artifacts (`SyncJoinRequest`, `SyncGrant`, `SyncPublicIdentity`, `SyncDeviceRecord`, `SyncManifest`, `SyncHead`, `SyncAppCatalog`, `SyncVault`, `SyncDeviceAbout`, `SyncDeparture`) carry both the Ed25519 signature and an ML-DSA-65 signature with a per-artifact FIPS 204 `context` (`pesto.sync.mldsa65.v1.<artifact>`). Both signatures must verify (AND-combiner).
  - Classical `keyID` remains `SHA256(ed25519PublicKey)` so existing device identifiers stay stable.
- **Strict Downgrade Refusal and Monotone Key Ratchet:**
  - When both the recipient and the expected approver have X-Wing capability, `SyncGrant.open` refuses a v1 grant (`SyncError.downgradeRefused`).
  - When a trusted device published an ML-DSA-65 public key, an OS 26+ verifier refuses any artifact missing its ML-DSA-65 signature (`SyncError.downgradeRefused`, or `false` for `SyncDeparture.verifies`).
  - A v1-only reader refuses a v2 grant or v2 inbox envelope (`unsupportedVersion`).
  - `SyncHighWater.pins` enforces a monotone ratchet per epoch: once a peer is seen with post-quantum keys, a replacement record for that peer in the same epoch cannot drop them.
- **Pairing Commitment:**
  - When post-quantum public keys are present on either side, the 8-word pairing code (`SyncPairingCode`), the QR pairing fingerprint (`SyncPairingTag.fingerprint`), and the QR HMAC transcripts (`requestTranscript`, `grantTranscript`) commit to both classical and post-quantum public keys under a `v2` domain tag. Classical-only pairs preserve exact `v1` bytes.
- **Companion Keychain Storage and Key Rotation:**
  - Post-quantum private keys are stored in separate this-device-only Keychain items (`net.copypesto.pesto.syncDevicePQKeys`, `net.copypesto.pesto.inboxPQKey`) using `integrityCheckedRepresentation`, leaving existing classical Keychain items untouched.
  - Running **Reset Sync** once all devices in a group are on OS 26+ starts a new epoch with a fresh sync key and removes this device's old-epoch `.pestogrant` files so no earlier X25519 grant protects the active sync key.

## Consequences
- Sync groups and iOS inboxes on macOS 26 / iOS 26 are protected against harvest-now-decrypt-later attacks via X-Wing HPKE and against signature forgery via hybrid Ed25519 + ML-DSA-65.
- macOS 15 and iOS 18 devices continue to sync and use the inbox using v1 classical cryptography without breaking existing stores.
- Tests: `InboxPostQuantumTests` and `SyncPostQuantumTests` (v1/v2 round trips, v2 refused by v1-only reader, grant and signature downgrade refusal, pairing commitment, monotone PQ ratchet, mixed-OS interop, and planted-defect checks).

## Docs affected
- `decisions/README.md`
- `docs/guide/privacy-and-security.md`
- `docs/sync-design.md`
- `README.md`
