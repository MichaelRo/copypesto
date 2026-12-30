// SPDX-License-Identifier: MIT
import Foundation
import SwiftData

public extension ShareCollectionsSnapshot {
    static func build(in context: ModelContext, lockedIDs: Set<UUID>) throws -> ShareCollectionsSnapshot {
        let boards = try context.fetch(FetchDescriptor<Pinboard>(sortBy: [SortDescriptor(\.sortOrder)]))
        let entries = boards
            .filter { !$0.isSmart && !lockedIDs.contains($0.id) }
            .prefix(maxEntries)
            .map {
                Entry(id: $0.id, name: $0.name, symbolName: $0.symbolName, colorHex: $0.colorHex)
            }
        return ShareCollectionsSnapshot(entries: entries)
    }
}
