// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation
import SwiftData

public extension StorageService {
    /// Replaces every plain SHA-256 fingerprint with its keyed form. It needs only the old hash, not the content, so
    /// no clip is decrypted, and the result equals what a fresh copy of the same content would store, so duplicates
    /// are still found. Idempotent. With nothing to change it does not touch the key, which a new install has not made
    /// yet.
    /// Returns how many items changed.
    @discardableResult
    func migrateContentHashes() async throws -> Int {
        try await migrateContentHashes { [encryption] in try encryption.loadOrCreateKey() }
    }

    internal func migrateContentHashes(loadKey: @Sendable () throws -> SymmetricKey) async throws -> Int {
        let prefix = ContentHash.prefix
        let legacy = FetchDescriptor<ClipboardItem>(predicate: #Predicate { !$0.contentHash.starts(with: prefix) })
        guard try modelContext.fetchCount(legacy) > 0, let key = try? loadKey() else { return 0 }
        var changed = 0
        try await forEachClip(matching: legacy) { item in
            guard let keyed = ContentHash.migrated(legacy: item.contentHash, key: key) else { return }
            item.contentHash = keyed
            changed += 1
        }
        return changed
    }
}
