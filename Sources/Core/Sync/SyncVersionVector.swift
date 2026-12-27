// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation

/// Bounded causal version vectors, deterministic conflict-copy IDs, and deterministic note merging for sync (ADR 0017).
public enum SyncVersionVector {
    /// Caps persisted and transmitted vectors so a peer can never grow metadata without bound.
    public static let maxEntries = 32

    public enum Order: Equatable, Sendable {
        case equal
        case before
        case after
        case concurrent
    }

    public static func sanitized(_ raw: [String: UInt64]?, pinning pinnedDeviceID: String? = nil) -> [String: UInt64] {
        guard let raw, !raw.isEmpty else { return [:] }
        let valid = raw.filter { SyncDeviceID.isValid($0.key) && $0.value > 0 }
        guard valid.count > maxEntries else { return valid }
        var kept: [(String, UInt64)] = []
        kept.reserveCapacity(maxEntries)
        if let pinned = pinnedDeviceID, let value = valid[pinned] {
            kept.append((pinned, value))
        }
        let remaining = valid
            .filter { $0.key != pinnedDeviceID }
            .sorted { lhs, rhs in
                lhs.value != rhs.value ? lhs.value > rhs.value : lhs.key > rhs.key
            }
            .prefix(maxEntries - kept.count)
        kept.append(contentsOf: remaining.map { ($0.key, $0.value) })
        return Dictionary(uniqueKeysWithValues: kept)
    }

    public static func compare(_ lhs: [String: UInt64], _ rhs: [String: UInt64]) -> Order {
        let keys = Set(lhs.keys).union(rhs.keys)
        var lhsLess = false
        var rhsLess = false
        for key in keys {
            let left = lhs[key] ?? 0
            let right = rhs[key] ?? 0
            if left < right { lhsLess = true }
            if left > right { rhsLess = true }
            if lhsLess, rhsLess { return .concurrent }
        }
        if lhsLess { return .before }
        if rhsLess { return .after }
        return .equal
    }

    public static func merged(_ lhs: [String: UInt64], _ rhs: [String: UInt64]) -> [String: UInt64] {
        var result = lhs
        for (key, value) in rhs {
            result[key] = max(result[key] ?? 0, value)
        }
        return sanitized(result)
    }

    public static func incremented(_ vector: [String: UInt64], for deviceID: String) -> [String: UInt64] {
        guard SyncDeviceID.isValid(deviceID) else { return sanitized(vector) }
        var result = sanitized(vector, pinning: deviceID)
        let current = result[deviceID] ?? 0
        let (next, overflow) = current.addingReportingOverflow(1)
        result[deviceID] = overflow ? UInt64.max : next
        return sanitized(result, pinning: deviceID)
    }

    /// Deterministic RFC 4122 v5-shaped UUID for the conflict copy preserving a losing concurrent text edit.
    /// Every device derives the exact same ID from `(originalID, losingEdit)` regardless of arrival order.
    public static func conflictCopyID(originalID: UUID, losingEdit: SyncStamp) -> UUID {
        let input = Data("pesto.sync.conflict.v1\0\(originalID.uuidString)\0\(losingEdit.encoded)".utf8)
        var bytes = Array(SHA256.hash(data: input).prefix(16))
        bytes[6] = (bytes[6] & 0x0F) | 0x50
        bytes[8] = (bytes[8] & 0x3F) | 0x80
        return UUID(uuid: (
            bytes[0], bytes[1], bytes[2], bytes[3],
            bytes[4], bytes[5], bytes[6], bytes[7],
            bytes[8], bytes[9], bytes[10], bytes[11],
            bytes[12], bytes[13], bytes[14], bytes[15]
        ))
    }

    /// Caps merged notes so repeated concurrent note edits from a peer can never grow metadata without bound.
    public static let maxMergedNoteLength = 16_384

    /// Associative, commutative, idempotent in-place merge for concurrent `userNote` edits across any number of
    /// devices and arrival orders.
    public static func mergeNotes(winning: String?, losing: String?) -> String? {
        let separator = "\n\n---\n"
        var unique = Set<String>()
        for candidate in [winning, losing].compactMap(\.self) {
            for rawPart in candidate.components(separatedBy: separator) {
                let trimmed = rawPart.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { continue }
                unique.insert(trimmed)
            }
        }
        guard !unique.isEmpty else { return nil }
        let joined = unique.sorted().joined(separator: separator)
        guard joined.count > maxMergedNoteLength else { return joined }
        return String(joined.prefix(maxMergedNoteLength))
    }
}
