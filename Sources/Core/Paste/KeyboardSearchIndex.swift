// SPDX-License-Identifier: MIT
import Darwin
import Foundation
import Synchronization

/// The keyboard's search text, normalized and folded to UTF-8 bytes once when the first word is typed rather than
/// running locale-aware string scanning over every clip on every keystroke (ADR 0007, ADR 0022).
final class KeyboardSearchIndex: Sendable, Equatable {
    struct Row {
        let entry: QuickInsertEntry
        let labelBytes: [UInt8]
        let extraBodyBytes: [[UInt8]]
    }

    private let entries: [QuickInsertEntry]
    private let built = Mutex<[Row]?>(nil)

    init(entries: [QuickInsertEntry]) {
        self.entries = entries
    }

    static func == (lhs: KeyboardSearchIndex, rhs: KeyboardSearchIndex) -> Bool {
        lhs === rhs || lhs.entries.count == rhs.entries.count
            && zip(lhs.entries, rhs.entries).allSatisfy { $0.id == $1.id }
    }

    static func foldedUTF8(_ text: String) -> [UInt8] {
        let normalized = KeyboardQuery.normalizedForSearch(text)
        let folded = normalized.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        return Array(folded.utf8)
    }

    static func contains(_ haystack: [UInt8], needle: [UInt8]) -> Bool {
        guard !needle.isEmpty else { return true }
        guard needle.count <= haystack.count else { return false }
        return haystack.withUnsafeBytes { hay in
            needle.withUnsafeBytes { memmem(hay.baseAddress, hay.count, $0.baseAddress, $0.count) != nil }
        }
    }

    func warm() {
        _ = rows
    }

    func clear() {
        built.withLock { $0 = nil }
    }

    var rows: [Row] {
        built.withLock { cached in
            if let cached { return cached }
            var seen = Set<UUID>()
            seen.reserveCapacity(entries.count)
            var made: [Row] = []
            made.reserveCapacity(entries.count)
            for entry in entries where seen.insert(entry.id).inserted {
                let label = entry.label()
                let labelBytes = Self.foldedUTF8(label)
                var extras: [[UInt8]] = []
                if !entry.text.isEmpty, entry.text != label {
                    extras.append(Self.foldedUTF8(entry.text))
                }
                if let recognized = entry.recognizedText, !recognized.isEmpty,
                   recognized != label, recognized != entry.text
                {
                    extras.append(Self.foldedUTF8(recognized))
                }
                made.append(Row(entry: entry, labelBytes: labelBytes, extraBodyBytes: extras))
            }
            cached = made
            return made
        }
    }
}
