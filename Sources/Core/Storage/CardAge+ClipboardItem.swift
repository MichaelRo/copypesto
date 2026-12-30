// SPDX-License-Identifier: MIT
import Foundation

public extension CardAge {
    static func interval(
        for item: ClipboardItem,
        inCollection _: Bool = false,
        now: Date = .now
    )
    -> TimeInterval {
        now.timeIntervalSince(item.timestamp)
    }

    static func text(for item: ClipboardItem, inCollection: Bool = false, now: Date = .now) -> String {
        text(interval: interval(for: item, inCollection: inCollection, now: now))
    }
}
