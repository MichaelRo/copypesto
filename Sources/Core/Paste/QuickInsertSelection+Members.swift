// SPDX-License-Identifier: MIT
import Foundation
import SwiftData

public extension QuickInsertSelection {
    /// Serialized container entry point (P0.1): acquires `StoreMutationGate.withReadLock` around an ephemeral
    /// `ModelContext` with `\.blob` prefetching inside `autoreleasepool` so concurrent deletes cannot `SIGTRAP`.
    static func set(
        in container: ModelContainer, now: Date, options: Options = Options(),
        recognizedTexts: RecognizedTextStore = RecognizedTextStore(),
        source: ((ClipboardItem) -> (name: String?, isThisDevice: Bool))? = nil,
        sourceApp: @escaping (ClipboardItem) -> SourceAppLook = { $0.sourceAppLook },
        text: @escaping (ClipboardItem) -> String? = { $0.blob?.decryptedText() },
        cleanTextCache: CleanTextCache? = nil
    ) throws
        -> QuickInsertSet
    {
        try StoreMutationGate.withReadLock(for: container) {
            try autoreleasepool {
                let context = ModelContext(container)
                return try set(
                    in: context, now: now, options: options, recognizedTexts: recognizedTexts,
                    source: source, sourceApp: sourceApp, text: text, cleanTextCache: cleanTextCache
                )
            }
        }
    }
}

extension QuickInsertSelection {
    static func members(
        ofBoards boards: [Pinboard], in context: ModelContext, locked: Set<UUID> = []
    ) throws
    -> [Members] {
        let capped = Array(boards.filter { !locked.contains($0.id) }.prefix(QuickInsertPolicy.maxCollections))
        let plainIDs = Set(capped.filter { !$0.isSmart }.map(\.id))
        let plainBuckets = try fetchPlainCollectionBuckets(
            plainIDs: plainIDs,
            limit: QuickInsertPolicy.collectionScanLimit,
            in: context
        )
        let allPlainItems = plainBuckets.values.flatMap(\.self)
        if !allPlainItems.isEmpty {
            CollectionOrder.warmMetadata(for: allPlainItems)
        }
        var smartWindow: [ClipboardItem]?
        var found: [Members] = []
        found.reserveCapacity(capped.count)
        for collection in capped {
            let items: [ClipboardItem]
            if collection.isSmart {
                if smartWindow == nil {
                    var newest = FetchDescriptor<ClipboardItem>(
                        sortBy: [SortDescriptor(\.timestamp, order: .reverse)]
                    )
                    newest.fetchLimit = QuickInsertPolicy.smartScanLimit
                    newest.relationshipKeyPathsForPrefetching = [\.blob]
                    smartWindow = try context.fetch(newest)
                }
                items = WidgetSnapshotSelection.smartMatches(
                    of: collection, in: smartWindow ?? [], limit: QuickInsertPolicy.maxCollectionClips, locked: locked
                )
            } else {
                items = CollectionOrder.sorted(plainBuckets[collection.id] ?? [])
            }
            found.append(Members(collection: collection, items: items))
        }
        return found
    }

    /// Reads up to `limit` newest clips per requested plain collection in one timestamp-sorted pass when possible,
    /// falling back per board only if another collection crowded the shared window before a requested board filled.
    static func fetchPlainCollectionBuckets(
        plainIDs: Set<UUID>,
        limit: Int,
        in context: ModelContext,
        sharedWindowLimit: Int? = nil
    ) throws
    -> [UUID: [ClipboardItem]] {
        guard !plainIDs.isEmpty, limit > 0 else { return [:] }
        if plainIDs.count == 1, let singleID = plainIDs.first {
            return try [singleID: fetchSinglePlainBoard(id: singleID, limit: limit, in: context)]
        }
        let windowLimit = sharedWindowLimit ?? min(plainIDs.count * limit * 2, 5000)
        var descriptor = FetchDescriptor<ClipboardItem>(
            predicate: #Predicate { $0.collectionID != nil },
            sortBy: [SortDescriptor(\.timestamp, order: .reverse)]
        )
        descriptor.fetchLimit = windowLimit
        descriptor.relationshipKeyPathsForPrefetching = [\.blob]
        let fetched = try context.fetch(descriptor)

        var buckets: [UUID: [ClipboardItem]] = [:]
        buckets.reserveCapacity(plainIDs.count)
        var fullCount = 0
        for item in fetched {
            guard let boardID = item.collectionID, plainIDs.contains(boardID) else { continue }
            let count = buckets[boardID]?.count ?? 0
            guard count < limit else { continue }
            buckets[boardID, default: []].append(item)
            if count + 1 == limit {
                fullCount += 1
                if fullCount == plainIDs.count { break }
            }
        }

        if fetched.count >= windowLimit {
            for boardID in plainIDs where (buckets[boardID]?.count ?? 0) < limit {
                buckets[boardID] = try fetchSinglePlainBoard(id: boardID, limit: limit, in: context)
            }
        }
        return buckets
    }

    private static func fetchSinglePlainBoard(
        id: UUID, limit: Int, in context: ModelContext
    ) throws
    -> [ClipboardItem] {
        var newest = FetchDescriptor<ClipboardItem>(
            predicate: #Predicate { $0.collectionID == id },
            sortBy: [SortDescriptor(\.timestamp, order: .reverse)]
        )
        newest.fetchLimit = limit
        newest.relationshipKeyPathsForPrefetching = [\.blob]
        return try context.fetch(newest)
    }
}
