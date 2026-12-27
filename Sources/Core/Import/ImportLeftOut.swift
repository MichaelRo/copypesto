// SPDX-License-Identifier: MIT
import Foundation

/// Why an entry of another app's library is not brought in.
public enum ImportLeftOutReason: CaseIterable, Sendable {
    /// Nothing in it that Pesto can read: empty, or only of a kind Pesto has no clip for.
    case unreadable
    case tooLarge
    /// Its picture, file or whole text is not in the app's folder any more, only a preview of it.
    case missingFile
    /// Past what one import may hold (`ClipboardAppLibraryReader.maxPayloadBytes`).
    case overBudget
    /// A sample the other app put there itself.
    case sample
    /// The app that made it marked the copy as private, as password managers do.
    case concealed
}

/// How many entries of a library stay out, by reason.
public struct ImportLeftOut: Equatable, Sendable {
    private var counts: [ImportLeftOutReason: Int] = [:]

    public init() {}

    public init(_ reason: ImportLeftOutReason, _ count: Int) {
        add(reason, count)
    }

    public subscript(reason: ImportLeftOutReason) -> Int {
        counts[reason] ?? 0
    }

    public var total: Int {
        counts.values.reduce(0, +)
    }

    public mutating func add(_ reason: ImportLeftOutReason, _ count: Int = 1) {
        guard count > 0 else { return }
        counts[reason, default: 0] += count
    }

    public mutating func add(_ other: ImportLeftOut) {
        for (reason, count) in other.counts {
            add(reason, count)
        }
    }
}
