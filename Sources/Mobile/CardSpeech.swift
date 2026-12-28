// SPDX-License-Identifier: MIT
import Foundation

enum CardSpeech {
    static func label(
        kind: String, summary: String, source: String?, age: String, isPinned: Bool, mark: String? = nil,
        collectionName: String? = nil
    )
    -> String {
        var parts = [kind, summary]
        if let source, !source.isEmpty { parts.append(source) }
        parts.append(age)
        if let collectionName, !collectionName.isEmpty {
            parts.append(String(localized: "in \(collectionName)"))
        }
        if let mark { parts.append(mark) }
        if isPinned { parts.append(String(localized: "Pinned")) }
        return parts.filter { !$0.isEmpty }.joined(separator: ", ")
    }
}
