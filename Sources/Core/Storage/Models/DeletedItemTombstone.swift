// SPDX-License-Identifier: MIT
import Foundation
import SwiftData

/// Tracks intentional per-item deletions so imports and restores can skip UUIDs the user has explicitly removed. Only
/// `StorageService.DeletionReason.user` (context menu, keyboard Delete, burn-after-paste) inserts tombstones; the
/// retention pruner, Clear Everything and a restore do not, because those aren't a statement of "I never want this
/// item again." Clear History with sync on inserts cleared ones (`isCleared`), which the other devices obey and a
/// restore or an import does not. Tombstones are forgotten after `StorageService.tombstoneLifetime`.
@Model
public final class DeletedItemTombstone {
    @Attribute(.unique) public var id: UUID
    public var deletedAt: Date
    /// Legacy unkeyed SHA-256 column kept only so pre-migration stores open; cleared by
    /// `StorageService.sealTombstoneHashes()` and never written on new rows (ADR 0002, ADR 0017).
    public var plainHash: String?
    /// Keyed HMAC-SHA256 (`ContentHash.stored`) of the deleted payload's plain SHA-256 for `#Predicate` lookup.
    public var keyedHash: String?
    /// AES-GCM ciphertext of the deleted payload's plain SHA-256 (bound to `id` + `.tombstone`) so sync outbox can
    /// still place the plain hash inside the encrypted sync segment without keeping it in the clear in SQLite.
    public var sealedPlainHash: Data?
    /// 12-byte AES-GCM nonce paired with `sealedPlainHash`.
    public var sealedPlainHashNonce: Data?
    public var changeClock: String?
    public var kindRaw: String?
    public var syncDirty: Bool?
    /// The cleared clip's last edit, which its record carries (`SyncTombstoneRecord.clearedEdit`).
    public var clearedEditClock: String?

    static let clearedKind = "clear"

    var isCleared: Bool {
        kindRaw == Self.clearedKind
    }

    public init(id: UUID, deletedAt: Date = .now) {
        self.id = id
        self.deletedAt = deletedAt
    }

    /// Stores the deleted clip's plain SHA-256 keyed for lookup and AES-GCM sealed for sync emission. Never falls back
    /// to storing the unkeyed hash in the clear if the key is unavailable or sealing fails.
    public func storePlainHash(_ plain: String?, encryption: BlobEncryption) {
        plainHash = nil
        guard let plain else {
            keyedHash = nil
            sealedPlainHash = nil
            sealedPlainHashNonce = nil
            return
        }
        do {
            let key = try encryption.loadOrCreateKey()
            let aad = BlobEncryption.associatedData(itemID: id, field: .tombstone)
            let envelope = try encryption.encrypt(Data(plain.utf8), associatedData: aad)
            keyedHash = ContentHash.stored(plain, key: key)
            sealedPlainHash = envelope.ciphertext
            sealedPlainHashNonce = envelope.nonce
        } catch {
            keyedHash = nil
            sealedPlainHash = nil
            sealedPlainHashNonce = nil
        }
    }

    /// Opens the sealed plain SHA-256 for writing into an encrypted sync record, falling back to `plainHash` only for
    /// rows from before the sealing migration.
    public func openPlainHash(encryption: BlobEncryption) -> String? {
        if let ciphertext = sealedPlainHash, let nonce = sealedPlainHashNonce {
            let aad = BlobEncryption.associatedData(itemID: id, field: .tombstone)
            let envelope = BlobEncryption.EncryptedEnvelope(ciphertext: ciphertext, nonce: nonce)
            guard let data = try? encryption.decrypt(envelope, associatedData: aad) else { return nil }
            return String(data: data, encoding: .utf8)
        }
        return plainHash
    }

    public func clearStoredHashes() {
        plainHash = nil
        keyedHash = nil
        sealedPlainHash = nil
        sealedPlainHashNonce = nil
    }
}
