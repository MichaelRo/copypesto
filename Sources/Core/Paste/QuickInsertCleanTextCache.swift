// SPDX-License-Identifier: MIT
import Foundation
import Synchronization

/// Verified non-secret text carried across rebuilds so an unchanged clip is neither decrypted nor secret-scanned
/// again (ADR 0022). Eligibility (sensitivity, lock, expiry, collection) is always checked fresh before any lookup.
public final class QuickInsertCleanTextCache: Sendable {
    private struct CachedText {
        let contentHash: String
        let byteSize: Int
        let textLength: Int
        let text: String
    }

    private let storage = Mutex<[UUID: CachedText]>([:])

    public init() {}

    func verifiedText(for item: ClipboardItem) -> String? {
        guard !item.contentHash.isEmpty else { return nil }
        return storage.withLock { map in
            guard let hit = map[item.id],
                  hit.contentHash == item.contentHash,
                  hit.byteSize == item.byteSize,
                  hit.textLength == item.textLength else { return nil }
            return hit.text
        }
    }

    func store(_ text: String, for item: ClipboardItem) {
        guard !item.contentHash.isEmpty else { return }
        storage.withLock {
            $0[item.id] = CachedText(
                contentHash: item.contentHash,
                byteSize: item.byteSize,
                textLength: item.textLength,
                text: text
            )
        }
    }

    func retain(only ids: Set<UUID>) {
        storage.withLock { map in
            map = map.filter { ids.contains($0.key) }
        }
    }

    public func removeAll() {
        storage.withLock { $0.removeAll() }
    }
}
