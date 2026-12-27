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
        let hash: UInt32
        let slot: UInt32
        var next: Int32
    }

    /// Flat chained hash table per band: O(1) insert, O(1) lookup, zero per-bucket heap arrays.
    private struct BandTable {
        var heads: [Int32] = []
        var nodes: [BandNode] = []

        mutating func reserve(additionalCount: Int) {
            nodes.reserveCapacity(nodes.count + additionalCount)
            let needed = max(64, nextPowerOfTwo((nodes.count + additionalCount) * 2))
            if heads.count < needed { rehash(to: needed) }
        }

        mutating func insert(hash: UInt32, slot: UInt32) {
            if heads.isEmpty || (nodes.count + 1) * 4 >= heads.count * 3 {
                rehash(to: max(64, heads.count * 2))
            }
            let bucket = Int(hash) & (heads.count - 1)
            let index = Int32(nodes.count)
            nodes.append(BandNode(hash: hash, slot: slot, next: heads[bucket]))
            heads[bucket] = index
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
                    return
                }
                previous = current
                current = node.next
            }
        }

        private mutating func rehash(to newSize: Int) {
            var newHeads = [Int32](repeating: -1, count: newSize)
            let mask = newSize - 1
            for index in nodes.indices {
                let bucket = Int(nodes[index].hash) & mask
                nodes[index].next = newHeads[bucket]
                newHeads[bucket] = Int32(index)
            }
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

    public mutating func insert(_ signature: TextSignature, for id: UUID) {
        if slots[id] != nil { remove(id) }
        let slot = UInt32(ids.count)
        ids.append(id)
        slots[id] = slot
        signatureSlab.append(contentsOf: signature.values)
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
        guard let slot = slots.removeValue(forKey: id) else { return }
        let base = Int(slot) * TextSignature.width
        for band in 0..<Self.bands {
            let hash = Self.hash(in: signatureSlab, base: base, band: band)
            tables[band].remove(hash: hash, slot: slot)
        }
        ids[Int(slot)] = nil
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
