// SPDX-License-Identifier: MIT
import Foundation
import SwiftData

public extension QuickInsertPictureStore {
    /// The still pictures of `set` to keep at full size: a few pinned ones, then the newest.
    static func listed(in set: QuickInsertSet) -> [QuickInsertEntry] {
        var seen = Set<UUID>()
        let stills = set.entries
            .filter { $0.kind == .image && !$0.isAnimated && $0.thumbnailRevision != nil }
            .filter { seen.insert($0.id).inserted }
            .sorted { $0.date > $1.date }
        let pinned = stills.filter { $0.section == .pinned }.prefix(maxPinned)
        let first = Set(pinned.map(\.id))
        return Array((pinned + stills.filter { !first.contains($0.id) }).prefix(maxPictures))
    }

    static func wanted(for set: QuickInsertSet, in context: ModelContext) -> [Wanted] {
        listed(in: set).compactMap { entry in
            guard let revision = entry.thumbnailRevision else { return nil }
            let id = entry.id
            return Wanted(id: id, revision: revision) {
                StoreMutationGate.withReadLock(for: context.container) {
                    autoreleasepool {
                        var descriptor = FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.id == id })
                        descriptor.fetchLimit = 1
                        descriptor.relationshipKeyPathsForPrefetching = [\.blob]
                        return (try? context.fetch(descriptor).first)?.quickInsertPictureData()
                    }
                }
            }
        }
    }
}
