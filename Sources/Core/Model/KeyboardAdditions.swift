// SPDX-License-Identifier: MIT
import Foundation

/// The clips the keyboard saved that Pesto has not taken yet, newest first, within bounds a keyboard can carry
/// (ADR 0104).
public struct KeyboardAdditions: Codable, Equatable, Sendable {
    public static let maxItems = 24
    public static let maxThumbnailBytes = 8 * QuickInsertPolicy.maxThumbnailBytes

    public private(set) var items: [KeyboardAddition]

    public init(items: [KeyboardAddition] = []) {
        self.items = items
    }

    public func adding(_ addition: KeyboardAddition) -> KeyboardAdditions {
        var kept: [KeyboardAddition] = []
        var thumbnailBytes = 0
        for item in [addition] + items where kept.count < Self.maxItems {
            let bytes = item.entry.thumbnail?.count ?? 0
            guard thumbnailBytes + bytes <= Self.maxThumbnailBytes else { continue }
            thumbnailBytes += bytes
            kept.append(item)
        }
        return KeyboardAdditions(items: kept)
    }

    /// What is still the keyboard's to show: a clip whose inbox file still waits, or one saved after the set was
    /// written. Once the app has drained the file and written the set, the set carries the clip itself.
    public func current(pendingInboxFiles: Set<String>, setCreatedAt: Date?) -> KeyboardAdditions {
        KeyboardAdditions(items: items.filter { item in
            pendingInboxFiles.contains(item.inboxFile) || setCreatedAt.map { item.entry.date > $0 } ?? true
        })
    }
}
