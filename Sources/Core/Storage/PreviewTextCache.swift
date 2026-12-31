// SPDX-License-Identifier: MIT
import Foundation
import Synchronization

/// Decrypted previews, so a search over thousands of items decrypts each once instead of on every keystroke.
/// Plaintext lives here, so it is cleared whenever the history locks or is cleared.
public final class PreviewTextCache: Sendable {
    private struct Key: Hashable {
        let id: UUID
        let nonce: Data
    }

    /// A dictionary that, when full, drops the entry that has been in it longest rather than all of them: a history at
    /// the 10,000-clip maximum fills a whole map, and emptying it made every card decrypt again as it drew.
    private struct Bounded<Value> {
        private var values: [Key: Value] = [:]
        private var order: [Key] = []
        private var oldest = 0
        var generation: UInt64 = 0

        var count: Int {
            values.count
        }

        subscript(key: Key) -> Value? {
            values[key]
        }

        mutating func insert(_ value: Value, for key: Key, capacity: Int) {
            if values[key] == nil {
                while values.count >= capacity, oldest < order.count {
                    values[order[oldest]] = nil
                    oldest += 1
                }
                order.append(key)
                if oldest > 1024, oldest * 2 > order.count {
                    order.removeFirst(oldest)
                    oldest = 0
                }
            }
            values[key] = value
        }

        var isEmpty: Bool {
            values.isEmpty
        }

        mutating func remove(ids: Set<UUID>) {
            guard !ids.isEmpty, !values.isEmpty else { return }
            let doomed = values.keys.filter { ids.contains($0.id) }
            guard !doomed.isEmpty else { return }
            for key in doomed {
                values[key] = nil
            }
            if oldest > 0 {
                order.removeFirst(min(oldest, order.count))
                oldest = 0
            }
            order.removeAll { ids.contains($0.id) }
            generation &+= 1
        }

        mutating func removeAll() {
            values.removeAll()
            order.removeAll()
            oldest = 0
            generation &+= 1
        }
    }

    public static let shared = PreviewTextCache(capacity: 10_000, textCapacity: 1024, metadataCapacity: 768)

    private let capacity: Int
    private let textCapacity: Int
    private let metadataCapacity: Int
    private let entries = Mutex(Bounded<String>())
    private let foldedEntries = Mutex(Bounded<String>())
    private let metadataEntries = Mutex(Bounded<ItemMetadata>())
    private let embeddingEntries = Mutex(Bounded<Data>())

    public init(capacity: Int = 10_000, textCapacity: Int? = nil, metadataCapacity: Int? = nil) {
        self.capacity = capacity
        self.textCapacity = textCapacity ?? capacity
        self.metadataCapacity = metadataCapacity ?? capacity
    }

    public var count: Int {
        entries.withLock { $0.count }
    }

    func cachedText(id: UUID, nonce: Data) -> String? {
        entries.withLock { $0[Key(id: id, nonce: nonce)] }
    }

    var foldedCount: Int {
        foldedEntries.withLock { $0.count }
    }

    var embeddingCount: Int {
        embeddingEntries.withLock { $0.count }
    }

    public var isEmpty: Bool {
        entries.withLock { $0.isEmpty } && foldedEntries.withLock { $0.isEmpty } && metadataEntries
            .withLock { $0.isEmpty } && embeddingEntries.withLock { $0.isEmpty }
    }

    public func text(id: UUID, nonce: Data, decrypt: () -> String?) -> String? {
        let key = Key(id: id, nonce: nonce)
        if let hit = entries.withLock({ $0[key] }) { return hit }
        guard let text = decrypt() else { return nil }
        entries.withLock { $0.insert(text, for: key, capacity: textCapacity) }
        return text
    }

    /// The preview folded for search (case and diacritics), computed once per preview.
    public func folded(id: UUID, nonce: Data, decrypt: () -> String?) -> String? {
        let key = Key(id: id, nonce: nonce)
        if let hit = foldedEntries.withLock({ $0[key] }) { return hit }
        guard let text = text(id: id, nonce: nonce, decrypt: decrypt) else { return nil }
        let folded = SearchMatching.fold(text)
        foldedEntries.withLock { $0.insert(folded, for: key, capacity: textCapacity) }
        return folded
    }

    /// Non-populating metadata lookup for bulk index passes (`ClipboardItem.uncachedMetadata`).
    public func cachedMetadata(id: UUID, nonce: Data) -> ItemMetadata? {
        metadataEntries.withLock { $0[Key(id: id, nonce: nonce)] }
    }

    var metadataCount: Int {
        metadataEntries.withLock { $0.count }
    }

    /// A clip's title, note and tags, opened once per ciphertext.
    public func metadata(id: UUID, nonce: Data, decrypt: () -> ItemMetadata?) -> ItemMetadata? {
        let key = Key(id: id, nonce: nonce)
        if let hit = metadataEntries.withLock({ $0[key] }) { return hit }
        guard let value = decrypt() else { return nil }
        metadataEntries.withLock { $0.insert(value, for: key, capacity: metadataCapacity) }
        return value
    }

    struct MetadataEnvelope {
        let id: UUID
        let nonce: Data
        let ciphertext: Data
    }

    /// Batch-opens sealed `ItemMetadata` envelopes using one hoisted key and reused `JSONDecoder`s, parallelizing
    /// large bursts so widget snapshots and collection sorts avoid per-item decoder and key-lookup overhead.
    func warmMetadata(_ inputs: [MetadataEnvelope]) {
        guard !inputs.isEmpty else { return }
        let (misses, startGeneration): ([MetadataEnvelope], UInt64) = metadataEntries.withLock { cache in
            (inputs.filter { cache[Key(id: $0.id, nonce: $0.nonce)] == nil }, cache.generation)
        }
        guard !misses.isEmpty, let symmetricKey = try? BlobEncryption.currentStoredKey() else { return }
        let decoded: [(Key, ItemMetadata)]
        if misses.count >= 64 {
            let workerCount = min(max(ProcessInfo.processInfo.activeProcessorCount, 2), 8)
            let chunkSize = (misses.count + workerCount - 1) / workerCount
            let buckets = Mutex<[[(Key, ItemMetadata)]]>(Array(repeating: [], count: workerCount))
            DispatchQueue.concurrentPerform(iterations: workerCount) { worker in
                let start = worker * chunkSize
                guard start < misses.count else { return }
                let end = min(start + chunkSize, misses.count)
                let decoder = JSONDecoder()
                var local: [(Key, ItemMetadata)] = []
                local.reserveCapacity(end - start)
                for index in start..<end {
                    let entry = misses[index]
                    let envelope = BlobEncryption.EncryptedEnvelope(ciphertext: entry.ciphertext, nonce: entry.nonce)
                    let aad = BlobEncryption.associatedData(itemID: entry.id, field: .metadata)
                    if let plain = try? BlobEncryption.unseal(envelope, using: symmetricKey, associatedData: aad),
                       let meta = try? decoder.decode(ItemMetadata.self, from: plain)
                    {
                        local.append((Key(id: entry.id, nonce: entry.nonce), meta))
                    }
                }
                buckets.withLock { $0[worker] = local }
            }
            decoded = buckets.withLock { $0.flatMap(\.self) }
        } else {
            let decoder = JSONDecoder()
            decoded = misses.compactMap { entry in
                let envelope = BlobEncryption.EncryptedEnvelope(ciphertext: entry.ciphertext, nonce: entry.nonce)
                let aad = BlobEncryption.associatedData(itemID: entry.id, field: .metadata)
                guard let plain = try? BlobEncryption.unseal(envelope, using: symmetricKey, associatedData: aad),
                      let meta = try? decoder.decode(ItemMetadata.self, from: plain) else { return nil }
                return (Key(id: entry.id, nonce: entry.nonce), meta)
            }
        }
        guard !decoded.isEmpty else { return }
        metadataEntries.withLock { cache in
            guard cache.generation == startGeneration else { return }
            for (key, meta) in decoded {
                cache.insert(meta, for: key, capacity: metadataCapacity)
            }
        }
    }

    /// A clip's search vector, opened once per ciphertext so a search over thousands of clips does not decrypt them all
    /// again on every keystroke.
    public func embedding(id: UUID, nonce: Data, decrypt: () -> Data?) -> Data? {
        let key = Key(id: id, nonce: nonce)
        if let hit = embeddingEntries.withLock({ $0[key] }) { return hit }
        guard let value = decrypt() else { return nil }
        embeddingEntries.withLock { $0.insert(value, for: key, capacity: capacity) }
        return value
    }

    public func remove(ids: some Sequence<UUID>) {
        let idSet = Set(ids)
        guard !idSet.isEmpty else { return }
        entries.withLock { $0.remove(ids: idSet) }
        foldedEntries.withLock { $0.remove(ids: idSet) }
        metadataEntries.withLock { $0.remove(ids: idSet) }
        embeddingEntries.withLock { $0.remove(ids: idSet) }
    }

    public func clear() {
        entries.withLock { $0.removeAll() }
        foldedEntries.withLock { $0.removeAll() }
        metadataEntries.withLock { $0.removeAll() }
        embeddingEntries.withLock { $0.removeAll() }
    }
}
