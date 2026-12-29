// SPDX-License-Identifier: MIT
import Foundation
import SwiftData

public extension QuickInsertThumbStore {
    /// The pictures `set` lists that have a revision, in the set's order, each thumbnail made from the clip's picture
    /// only when it is asked for.
    static func wanted(for set: QuickInsertSet, in context: ModelContext) -> [Wanted] {
        set.entries.compactMap { entry in
            guard entry.kind == .image, let revision = entry.thumbnailRevision else { return nil }
            let id = entry.id
            return Wanted(id: id, revision: revision) {
                StoreMutationGate.withReadLock(for: context.container) {
                    autoreleasepool {
                        var descriptor = FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.id == id })
                        descriptor.fetchLimit = 1
                        descriptor.relationshipKeyPathsForPrefetching = [\.blob]
                        return (try? context.fetch(descriptor).first)?.quickInsertThumbnailData()
                    }
                }
            }
        }
    }
}
