// SPDX-License-Identifier: MIT
import Foundation

/// Minimal sealed list of unlocked manual collections offered in the iOS Share Sheet (ADR 0021, UX 24).
/// Never holds any clip content, smart collections, or locked collections, and is removed on History Lock or Clear.
public struct ShareCollectionsSnapshot: Codable, Equatable, Sendable {
    public struct Entry: Codable, Equatable, Sendable, Identifiable {
        public let id: UUID
        public let name: String
        public let symbolName: String
        public let colorHex: String

        public init(id: UUID, name: String, symbolName: String, colorHex: String) {
            self.id = id
            self.name = name
            self.symbolName = symbolName
            self.colorHex = colorHex
        }
    }

    public static let maxEntries = 100

    public let entries: [Entry]

    public init(entries: [Entry]) {
        self.entries = Array(entries.prefix(Self.maxEntries))
    }
}
