// SPDX-License-Identifier: MIT
import Foundation

/// Finds clips whose text looks like another's, by banding their `TextSignature`s (locality-sensitive hashing): two
/// signatures that agree on every row of one band land in one bucket. In memory only; rebuilt from the sealed
/// signatures at launch.
public struct SimilarityIndex: Sendable {
    public struct Match: Equatable, Sendable {
        public let id: UUID
        public let similarity: Double
    }

    static let bands = 16
    static let rowsPerBand = TextSignature.width / bands

    private struct BandNode {
        static let tombstone: UInt32 = .max
        let hash: UInt32
        var slot: UInt32
        var next: Int32
    }

    /// Flat chained hash table per band: O(1) insert, O(1) lookup, zero per-bucket heap arrays.
    /// Deleted nodes are marked with `BandNode.tombstone` and compacted out on `rehash`.
    private struct BandTable {
        var heads: [Int32] = []
        var nodes: [BandNode] = []
        var liveCount = 0

        mutating func reserve(additionalCount: Int) {
            nodes.reserveCapacity(nodes.count + additionalCount)
            let needed = max(64, nextPowerOfTwo((liveCount + additionalCount) * 2))
            if heads.count < needed { rehash(to: needed) }
        }

        mutating func insert(hash: UInt32, slot: UInt32) {
            if heads.isEmpty || (liveCount + 1) * 4 >= heads.count * 3 {
                let target = max(64, nextPowerOfTwo(max(heads.count * 2, (liveCount + 1) * 2)))
                rehash(to: target)
            } else if nodes.count > max(128, liveCount * 2) {
                rehash(to: max(64, nextPowerOfTwo((liveCount + 1) * 2)))
            }
            let bucket = Int(hash) & (heads.count - 1)
            let index = Int32(nodes.count)
            nodes.append(BandNode(hash: hash, slot: slot, next: heads[bucket]))
            heads[bucket] = index
            liveCount += 1
        }

        mutating func remove(hash: UInt32, slot: UInt32) {
            guard !heads.isEmpty else { return }
            let bucket = Int(hash) & (heads.count - 1)
            var previous: Int32 = -1
            var current = heads[bucket]
            while current >= 0 {
                let node = nodes[Int(current)]
                if node.hash == hash, node.slot == slot {
                    if previous < 0 {
                        heads[bucket] = node.next
                    } else {
                        nodes[Int(previous)].next = node.next
                    }
                    nodes[Int(current)].slot = BandNode.tombstone
                    nodes[Int(current)].next = -1
                    liveCount = max(0, liveCount - 1)
                    return
                }
                previous = current
                current = node.next
            }
        }

        private mutating func rehash(to newSize: Int) {
            var newHeads = [Int32](repeating: -1, count: newSize)
            var compacted: [BandNode] = []
            compacted.reserveCapacity(liveCount)
            let mask = newSize - 1
            for node in nodes where node.slot != BandNode.tombstone {
                let bucket = Int(node.hash) & mask
                let idx = Int32(compacted.count)
                compacted.append(BandNode(hash: node.hash, slot: node.slot, next: newHeads[bucket]))
                newHeads[bucket] = idx
            }
            nodes = compacted
            heads = newHeads
        }

        private func nextPowerOfTwo(_ value: Int) -> Int {
            var size = 1
            while size < value {
                size <<= 1
            }
            return size
        }

        var approximateBytes: Int {
            heads.count * 4 + nodes.count * 12
        }
    }

    /// Flat slot-indexed slab of MinHash values (`slot * 64 ..< slot * 64 + 64`), avoiding per-clip array headers.
    private var signatureSlab: [UInt32] = []
    private var tables: [BandTable] = Array(repeating: BandTable(), count: bands)
    private var slots: [UUID: UInt32] = [:]
    private var ids: [UUID?] = []
    private var freeSlots: [UInt32] = []
    /// Tracks IDs mutated or removed while an async paged reload is in flight so stale page snapshots never resurrect
    /// deleted/secreted clips or overwrite newer signatures.
    private var mutatedDuringLoad: Set<UUID>?

    public init() {}

    public var count: Int {
        slots.count
    }

    /// An estimate of the memory the index holds, for the budget tests.
    public var approximateBytes: Int {
        signatureSlab.count * 4
            + tables.reduce(0) { $0 + $1.approximateBytes }
            + slots.count * 28
            + ids.count * 17
    }

    public mutating func beginLoad() {
        self = SimilarityIndex()
        mutatedDuringLoad = []
    }

    public mutating func finishLoad(_ entries: [(id: UUID, signature: TextSignature)]) {
        let skipped = mutatedDuringLoad ?? []
        mutatedDuringLoad = nil
        let filtered = skipped.isEmpty ? entries : entries.filter { !skipped.contains($0.id) }
        insertBatch(filtered)
    }

    public mutating func insert(_ signature: TextSignature, for id: UUID) {
        mutatedDuringLoad?.insert(id)
        if slots[id] != nil { remove(id) }
        let slot: UInt32
        if let reused = freeSlots.popLast() {
            slot = reused
            ids[Int(slot)] = id
            let base = Int(slot) * TextSignature.width
            signatureSlab.replaceSubrange(base..<(base + TextSignature.width), with: signature.values)
        } else {
            slot = UInt32(ids.count)
            ids.append(id)
            signatureSlab.append(contentsOf: signature.values)
        }
        slots[id] = slot
        for band in 0..<Self.bands {
            tables[band].insert(hash: Self.hash(of: signature.values, band: band), slot: slot)
        }
    }

    /// Loads a batch in O(N) by pre-reserving the slab and band hash tables once.
    public mutating func insertBatch(_ entries: [(id: UUID, signature: TextSignature)]) {
        guard !entries.isEmpty else { return }
        ids.reserveCapacity(ids.count + entries.count)
        slots.reserveCapacity(slots.count + entries.count)
        signatureSlab.reserveCapacity(signatureSlab.count + entries.count * TextSignature.width)
        for band in 0..<Self.bands {
            tables[band].reserve(additionalCount: entries.count)
        }
        for (id, signature) in entries {
            insert(signature, for: id)
        }
    }

    public mutating func remove(_ id: UUID) {
        mutatedDuringLoad?.insert(id)
        guard let slot = slots.removeValue(forKey: id) else { return }
        let base = Int(slot) * TextSignature.width
        for band in 0..<Self.bands {
            let hash = Self.hash(in: signatureSlab, base: base, band: band)
            tables[band].remove(hash: hash, slot: slot)
        }
        ids[Int(slot)] = nil
        freeSlots.append(slot)
    }

    public mutating func removeAll() {
        self = SimilarityIndex()
    }

    /// The clips at least `threshold` like `signature`, most alike first, never `excluding` itself.
    public func matches(for signature: TextSignature, threshold: Double = 0.5, excluding: UUID? = nil) -> [Match] {
        var seen = Set<UInt32>()
        var found: [Match] = []
        let queryValues = signature.values
        let minAgree = Int(ceil(threshold * Double(TextSignature.width) - 1e-12))
        signatureSlab.withUnsafeBufferPointer { slab in
            for band in 0..<Self.bands {
                let table = tables[band]
                guard !table.heads.isEmpty else { continue }
                let hash = Self.hash(of: queryValues, band: band)
                var current = table.heads[Int(hash) & (table.heads.count - 1)]
                while current >= 0 {
                    let node = table.nodes[Int(current)]
                    current = node.next
                    guard node.hash == hash, seen.insert(node.slot).inserted,
                          let id = ids[Int(node.slot)], id != excluding else { continue }
                    let base = Int(node.slot) * TextSignature.width
                    var same = 0
                    for offset in 0..<TextSignature.width where slab[base + offset] == queryValues[offset] {
                        same += 1
                    }
                    if same >= minAgree {
                        let similarity = Double(same) / Double(TextSignature.width)
                        if similarity >= threshold { found.append(Match(id: id, similarity: similarity)) }
                    }
                }
            }
        }
        return found.sorted { $0.similarity > $1.similarity }
    }

    private static func hash(of values: [UInt32], band: Int) -> UInt32 {
        var hash: UInt32 = 2_166_136_261
        let start = band * rowsPerBand
        for row in 0..<rowsPerBand {
            hash = (hash ^ values[start + row]) &* 16_777_619
        }
        return hash
    }

    private static func hash(in slab: [UInt32], base: Int, band: Int) -> UInt32 {
        var hash: UInt32 = 2_166_136_261
        let start = base + band * rowsPerBand
        for row in 0..<rowsPerBand {
            hash = (hash ^ slab[start + row]) &* 16_777_619
        }
        return hash
    }
}
