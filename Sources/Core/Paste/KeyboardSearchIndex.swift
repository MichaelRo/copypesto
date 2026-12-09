// SPDX-License-Identifier: MIT
import Foundation
import Synchronization

/// The keyboard's search text, normalized once when the first word is typed rather than for every clip on every
/// keystroke: with hundreds of clips and their recognized text that was most of a keystroke's time.
final class KeyboardSearchIndex: Sendable, Equatable {
    struct Row {
        let entry: QuickInsertEntry
        let label: String
        let body: [String]
    }

    private let entries: [QuickInsertEntry]
    private let built = Mutex<[Row]?>(nil)

    init(entries: [QuickInsertEntry]) {
        self.entries = entries
    }

    static func == (lhs: KeyboardSearchIndex, rhs: KeyboardSearchIndex) -> Bool {
        lhs === rhs || lhs.entries.map(\.id) == rhs.entries.map(\.id)
    }

    var rows: [Row] {
        built.withLock { cached in
            if let cached { return cached }
            var seen = Set<UUID>()
            let made = entries.filter { seen.insert($0.id).inserted }.map { entry in
                Row(
                    entry: entry, label: KeyboardQuery.normalizedForSearch(entry.label()),
                    body: [entry.label(), entry.text, entry.recognizedText].compactMap(\.self)
                        .map(KeyboardQuery.normalizedForSearch)
                )
            }
            cached = made
            return made
        }
    }
}
