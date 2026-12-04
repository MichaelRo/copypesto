// SPDX-License-Identifier: MIT
import Foundation
import SwiftData

/// The clip behind a learned text rule and up to a limit of its text (ADR 0093).
public struct LearnedRuleClipText: Equatable, Sendable {
    public let clipID: UUID
    public let text: String

    public init(clipID: UUID, text: String) {
        self.clipID = clipID
        self.text = text
    }
}

public extension StorageService {
    /// The clip in the live history whose keyed content hash is `contentHash`, with the first `limit` characters of its
    /// text, for Show on a learned text rule. Nil when no clip holds it, or the only clips that do are in a collection
    /// locked on this device (ADR 0081). The rule never holds the text, so Clear History makes it unreachable. The
    /// caller asks the person to authenticate first.
    func learnedRuleClip(contentHash: String, locked: Set<UUID>, limit: Int) throws -> LearnedRuleClipText? {
        for clip in try modelContext.fetch(Self.holding([contentHash]))
            where !ShortcutClipSearch.isInLockedCollection(clip, locked: locked)
        {
            if let text = clip.blob?.decryptedText() {
                return LearnedRuleClipText(clipID: clip.id, text: String(text.prefix(limit)))
            }
        }
        return nil
    }
}
