// SPDX-License-Identifier: MIT
import Foundation

/// Spots the person pasting several clips from the shelf one after another, reopening it each time: what Paste One by
/// One does with one selection. A run is `length` shelf pastes, each within `gap` of the one before; it counts once.
public struct ShelfPasteRun: Sendable {
    public static let length = 3
    public static let gap: TimeInterval = 90

    private var lastPasteAt: Date?
    private var pastesInRun = 0

    public init() {}

    /// Notes one shelf paste; true only for the paste that makes the current run long enough.
    public mutating func notePaste(at date: Date) -> Bool {
        if let lastPasteAt, date.timeIntervalSince(lastPasteAt) <= Self.gap, date >= lastPasteAt {
            pastesInRun += 1
        } else {
            pastesInRun = 1
        }
        lastPasteAt = date
        return pastesInRun == Self.length
    }
}
