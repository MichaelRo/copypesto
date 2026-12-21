# 0018. Post-quantum hybrid key exchange and signatures protect sync and the iOS inbox on OS 26+ with strict downgrade refusal

Status: Accepted

## Context
Pesto encrypts clip history, backups and synced clip data with AES-256-GCM, SHA-256, HKDF-SHA256, HMAC-SHA256 and
PBKDF2-HMAC-SHA256, which retain ≥ 128-bit security against quantum adversaries (Grover's algorithm). However, classical
Curve25519 asymmetric envelopes and Ed25519 signatures alone are vulnerable to "harvest now, decrypt later" attacks on
untrusted sync folders (ADR 0017) and future quantum forgery:
1. Sync pairing grants (`SyncGrant`, ADR 0017) sit in untrusted cloud folders.
2. The iOS Share and Keyboard inbox (`InboxEnvelope`, ADR 0021) seals items asymmetrically in the app group.
3. All signed sync artifacts relied solely on Ed25519.

Apple CryptoKit on macOS 26 and iOS/iPadOS 26 provides native FIPS 203/204 and IETF hybrid primitives: **X-Wing**
(`XWingMLKEM768X25519`, HPKE suite `XWingMLKEM768X25519_SHA256_AES_GCM_256`) and **ML-DSA-65** (`MLDSA65`). Because
Pesto supports macOS 15 and iOS/iPadOS 18 (ADR 0020), both protocols must interoperate with older OS releases while
refusing silent downgrades between OS 26+ devices.

## Decision
- **X-Wing HPKE for Sync Grants (v2) and iOS Inbox (v2):**
  - On macOS 26 and iOS/iPadOS 26, each device generates a companion **X-Wing (`ML-KEM-768 + X25519`)** key pair for
    sync pairing and (on iOS) for the shared inbox.
  - `SyncGrant` v2 and `InboxEnvelope` v2 (`PESTOINB` version `2`) seal with
    `HPKE.Ciphersuite.XWingMLKEM768X25519_SHA256_AES_GCM_256` using distinct domain-separated HPKE `info` contexts
    (`"pesto.sync.grant.v2" || vaultID || epoch || deviceID` as both `info` and AAD for `SyncGrant`; `"pesto.inbox.v2"`
    as `info` with the full wire header `PESTOINB || 0x02 || keyID || encapsulatedKey` as AAD for `InboxEnvelope`).
  - Devices running macOS 15 or iOS/iPadOS 18 fall back to v1 (`Curve25519_SHA256_ChachaPoly`).
- **Hybrid Ed25519 + ML-DSA-65 Sync Signatures:**
  - On macOS 26 and iOS/iPadOS 26, each device generates a companion **ML-DSA-65** signing key (NIST Level 3, matching
    ML-KEM-768's Level 3 in X-Wing).
  - All signed sync artifacts (`SyncJoinRequest`, `SyncGrant`, `SyncPublicIdentity`, `SyncDeviceRecord`, `SyncManifest`,
    `SyncHead`, `SyncAppCatalog`, `SyncVault`, `SyncDeviceAbout`, `SyncDeparture`) carry both the Ed25519 signature and
    an ML-DSA-65 signature with per-artifact FIPS 204 `context` (`pesto.sync.mldsa65.v1.<artifact>`). Both signatures
    must verify (AND-combiner).
  - Classical `keyID` remains `SHA256(ed25519PublicKey)` so device identifiers stay stable.
- **Strict Downgrade Refusal & Monotone Key Ratchet:**
  - When both recipient and expected approver have X-Wing capability, `SyncGrant.open` refuses a v1 grant
    (`SyncError.downgradeRefused`).
  - When a trusted device has published an ML-DSA-65 public key, an OS 26+ verifier refuses any artifact missing its
    ML-DSA-65 signature (`SyncError.downgradeRefused`, or `false` for `SyncDeparture.verifies`).
  - A v1-only reader refuses v2 grants and v2 inbox envelopes (`unsupportedVersion`).
  - `SyncHighWater.pins` and `SyncGroup.trust(pinnedKeys:)` pin both a peer's classical (`signing`, `agreement`) and
    post-quantum (`pqSigning`, `pqAgreement`) keys for the duration of an epoch: once a peer is seen, a replacement
    record for that peer in the same epoch cannot substitute its keys or drop its post-quantum keys. Upgrading from
    classical-only (`nil`) to post-quantum (`non-nil`) while classical keys remain unchanged is allowed; recovery from
    Keychain loss uses Leave Sync + rejoin (new device ID) or Reset Sync (new epoch).
- **Pairing Commitment:**
  - When post-quantum public keys are present on either side, the 8-word pairing code (`SyncPairingCode`, via
    `pairingKeyMaterial` under `pesto.pair.keys.v2`) and the QR pairing fingerprint (`SyncPairingTag.fingerprint` under
    `pesto.sync.pair-code.keys.v2`) commit to both classical and post-quantum public keys under `v2` domain tags, while
    QR HMAC transcripts (`requestTranscript`, `grantTranscript`) keep their `"req"`/`"grant"` prefixes and append
    length-prefixed PQ keys inline. Classical-only pairs preserve exact `v1` bytes.
- **Companion Keychain Storage & Rotation:**
  - Post-quantum private keys live in separate this-device-only Keychain items (`net.copypesto.pesto.syncDevicePQKeys`,
    `net.copypesto.pesto.inboxPQKey`) using `integrityCheckedRepresentation`, leaving classical items untouched.
  - Running **Reset Sync** once all devices in a group are on OS 26+ rotates to a fresh epoch/sync key and removes old
    `.pestogrant` files so no earlier X25519 grant protects the active sync key.

## Consequences
- Sync groups and iOS inboxes on OS 26+ resist harvest-now-decrypt-later attacks via X-Wing HPKE and signature forgery
  via hybrid Ed25519 + ML-DSA-65.
- macOS 15 and iOS 18 devices continue interoperating via v1 classical cryptography without breaking existing stores.
- Tests: `InboxPostQuantumTests` and `SyncPostQuantumTests` (v1/v2 round trips, v2 refused by v1 reader, grant and
  signature downgrade refusal, pairing commitment, monotone PQ ratchet, mixed-OS interop, planted-defect checks).

## Docs affected
`decisions/README.md`, `docs/guide/privacy-and-security.md`, `docs/sync-design.md`, `README.md`.
