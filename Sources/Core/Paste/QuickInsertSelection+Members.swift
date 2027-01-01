// SPDX-License-Identifier: MIT
import Foundation
import SwiftData

public extension QuickInsertSelection {
    /// Serialized container entry point (P0.1, P0-7): acquires `StoreMutationGate.withReadLock` only for lightweight
    /// SwiftData reads; on cold/miss paths with default blob decryption, decrypts and secret-scans candidate blobs in
    /// parallel outside the read lock so concurrent writers are never stalled.
    static func set(
        in container: ModelContainer, now: Date, options: Options = Options(),
        recognizedTexts: RecognizedTextStore = RecognizedTextStore(),
        source: ((ClipboardItem) -> (name: String?, isThisDevice: Bool))? = nil,
        sourceApp: @escaping (ClipboardItem) -> SourceAppLook = { $0.sourceAppLook },
        text: ((ClipboardItem) -> String?)? = nil,
        cleanTextCache: CleanTextCache? = nil
    ) throws
        -> QuickInsertSet
    {
        if let customText = text {
            return try StoreMutationGate.withReadLock(for: container) {
                try autoreleasepool {
                    let context = ModelContext(container)
                    return try set(
                        in: context, now: now, options: options, recognizedTexts: recognizedTexts,
                        source: source, sourceApp: sourceApp, text: customText, cleanTextCache: cleanTextCache
                    )
                }
            }
        }
        let effectiveCache = cleanTextCache ?? CleanTextCache()
        let startGeneration = effectiveCache.currentGeneration
        let ocrKey = recognizedTexts.loadKey()
        let reader = Reader(
            text: { $0.blob?.decryptedText() },
            recognizedText: { item in
                RecognizedText.rawText(of: item, store: recognizedTexts, key: ocrKey)
            },
            source: source ?? { defaultSource(for: $0) },
            sourceApp: sourceApp
        )
        let phaseAContext = PhaseAContext(
            now: now, options: options, reader: reader, cache: effectiveCache, expectedGeneration: startGeneration
        )
        let phaseA = try collectOrBuildWarm(in: container, context: phaseAContext)
        if let warmSet = phaseA.builtSet {
            return warmSet
        }
        if !Task.isCancelled, effectiveCache.currentGeneration == startGeneration {
            decryptAndScreenInParallel(phaseA.misses, into: effectiveCache, expectedGeneration: startGeneration)
        }
        if Task.isCancelled || effectiveCache.currentGeneration != startGeneration {
            throw CancellationError()
        }
        return try StoreMutationGate.withReadLock(for: container) {
            try autoreleasepool {
                guard !Task.isCancelled, effectiveCache.currentGeneration == startGeneration else {
                    throw CancellationError()
                }
                let context = ModelContext(container)
                return try set(
                    in: context, now: now, options: options, reader: reader,
                    cleanTextCache: effectiveCache, expectedCacheGeneration: startGeneration
                )
            }
        }
    }
}

private extension QuickInsertSelection {
    struct SealedTextCandidate {
        let id: UUID
        let contentHash: String
        let byteSize: Int
        let textLength: Int
        let payload: ClipboardBlob.SealedPayload
    }

    struct PhaseAResult {
        let builtSet: QuickInsertSet?
        let misses: [SealedTextCandidate]
    }

    struct PhaseAContext {
        let now: Date
        let options: Options
        let reader: Reader
        let cache: CleanTextCache
        let expectedGeneration: UInt64
    }

    static func collectOrBuildWarm(
        in container: ModelContainer,
        context params: PhaseAContext
    ) throws
    -> PhaseAResult {
        let now = params.now
        let options = params.options
        let reader = params.reader
        let cache = params.cache
        let expectedGeneration = params.expectedGeneration
        return try StoreMutationGate.withReadLock(for: container) {
            try autoreleasepool {
                guard !Task.isCancelled, cache.currentGeneration == expectedGeneration else {
                    throw CancellationError()
                }
                let context = ModelContext(container)
                // Avoid blanket `\.blob` prefetching across up to 5,000 rows; only winning misses fault their blobs.
                let pinned = try WidgetSnapshotSelection.newestPinned(
                    in: context, locked: options.lockedCollectionIDs,
                    limit: QuickInsertPolicy.scanLimit, prefetchBlobs: false
                )
                var recentDesc = FetchDescriptor<ClipboardItem>(
                    predicate: #Predicate { !$0.isPinned },
                    sortBy: [SortDescriptor(\.timestamp, order: .reverse)]
                )
                recentDesc.fetchLimit = QuickInsertPolicy.scanLimit
                let recent = try context.fetch(recentDesc)
                let chosen = try members(of: options, in: context, prefetchBlobs: false)
                let misses = extractTextMisses(
                    pinned: pinned, recent: recent, collections: chosen,
                    locked: options.lockedCollectionIDs, cache: cache
                )
                // Warm path: zero text misses, so build the set directly on the fetched rows without a second pass.
                if misses.isEmpty {
                    guard !Task.isCancelled, cache.currentGeneration == expectedGeneration else {
                        throw CancellationError()
                    }
                    let builtLists = lists(
                        pinned: pinned, recent: recent, collections: chosen, reader: reader,
                        rememberFillIns: options.rememberFillIns, locked: options.lockedCollectionIDs,
                        cleanTextCache: cache, expectedCacheGeneration: expectedGeneration
                    )
                    let warmSet = QuickInsertSet(
                        createdAt: now, entries: builtLists.entries, collections: builtLists.collections,
                        returnsAfterInsert: options.returnsAfterInsert,
                        accent: options.accent, keyboardSize: options.keyboardSize,
                        keyboardEnabled: options.keyboardEnabled, autoFillEnabled: options.autoFillEnabled,
                        capture: options.keyboardCapture, asksWithModel: options.asksWithModel,
                        hidesWhileCaptured: options.hidesWhileCaptured
                    )
                    return PhaseAResult(builtSet: warmSet, misses: [])
                }
                return PhaseAResult(builtSet: nil, misses: misses)
            }
        }
    }

    private struct MissCollector {
        let locked: Set<UUID>
        let cache: CleanTextCache
        let maxCandidates = QuickInsertPolicy.maxPinned + QuickInsertPolicy.maxSnippets + QuickInsertPolicy.maxRecent
        var remainingBudget = QuickInsertPolicy.maxTotalBytes
        var seen: Set<UUID> = []
        var candidates: [SealedTextCandidate] = []

        mutating func collect(from items: [ClipboardItem], slotLimit: inout Int) {
            for item in items where slotLimit > 0 && remainingBudget > 0 && candidates.count < maxCandidates {
                guard seen.insert(item.id).inserted else { continue }
                guard item.type != .image, QuickInsertSelection.isEligible(item, locked: locked),
                      !item.contentHash.isEmpty, item.byteSize <= QuickInsertPolicy.maxEntryBytes else { continue }
                if let verdict = cache.textVerdict(for: item) {
                    if case let .clean(cached) = verdict {
                        let cost = EncodedText.bytes(cached)
                        if cost <= remainingBudget {
                            remainingBudget -= cost
                            slotLimit -= 1
                        }
                    }
                    continue
                }
                guard item.byteSize <= remainingBudget,
                      let payload = item.blob?.detachedSealedPayload else { continue }
                remainingBudget -= min(remainingBudget, max(item.byteSize, 1))
                slotLimit -= 1
                candidates.append(SealedTextCandidate(
                    id: item.id, contentHash: item.contentHash,
                    byteSize: item.byteSize, textLength: item.textLength, payload: payload
                ))
            }
        }
    }

    static func extractTextMisses(
        pinned: [ClipboardItem],
        recent: [ClipboardItem],
        collections: [Members],
        locked: Set<UUID>,
        cache: CleanTextCache
    )
    -> [SealedTextCandidate] {
        var collector = MissCollector(locked: locked, cache: cache)
        var pinSlots = QuickInsertPolicy.maxPinned + QuickInsertPolicy.maxSnippets
        var recentSlots = QuickInsertPolicy.maxRecent
        collector.collect(from: pinned.filter { $0.collectionID == nil }, slotLimit: &pinSlots)
        collector.collect(from: recent, slotLimit: &recentSlots)
        collector.collect(from: pinned.filter { $0.collectionID != nil }, slotLimit: &pinSlots)
        for group in collections {
            var boardSlots = QuickInsertPolicy.maxCollectionClips
            collector.collect(from: group.items, slotLimit: &boardSlots)
        }
        return collector.candidates
    }

    static func decryptAndScreenInParallel(
        _ candidates: [SealedTextCandidate],
        into cache: CleanTextCache,
        expectedGeneration: UInt64
    ) {
        let count = candidates.count
        if count <= 2 {
            for candidate in candidates {
                screenCandidate(candidate, into: cache, expectedGeneration: expectedGeneration)
            }
            return
        }
        DispatchQueue.concurrentPerform(iterations: count) { index in
            screenCandidate(candidates[index], into: cache, expectedGeneration: expectedGeneration)
        }
    }

    static func screenCandidate(
        _ candidate: SealedTextCandidate,
        into cache: CleanTextCache,
        expectedGeneration: UInt64
    ) {
        guard cache.currentGeneration == expectedGeneration else { return }
        guard let body = ClipboardBlob.decryptText(candidate.payload) else { return }
        if body.isEmpty || body.utf8.count > QuickInsertPolicy.maxEntryBytes
            || SensitiveContentDetector.detectAnywhere(in: body) != nil
        {
            cache.storePrewarmed(
                .rejected, id: candidate.id, contentHash: candidate.contentHash,
                byteSize: candidate.byteSize, textLength: candidate.textLength,
                expectedGeneration: expectedGeneration
            )
            return
        }
        cache.storePrewarmed(
            .clean(body), id: candidate.id, contentHash: candidate.contentHash,
            byteSize: candidate.byteSize, textLength: candidate.textLength,
            expectedGeneration: expectedGeneration
        )
    }
}

extension QuickInsertSelection {
    static func members(
        ofBoards boards: [Pinboard], in context: ModelContext,
        locked: Set<UUID> = [], prefetchBlobs: Bool = true
    ) throws
    -> [Members] {
        let capped = Array(boards.filter { !locked.contains($0.id) }.prefix(QuickInsertPolicy.maxCollections))
        let plainIDs = Set(capped.filter { !$0.isSmart }.map(\.id))
        let plainBuckets = try fetchPlainCollectionBuckets(
            plainIDs: plainIDs,
            limit: QuickInsertPolicy.collectionScanLimit,
            in: context,
            prefetchBlobs: prefetchBlobs
        )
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
                    if prefetchBlobs { newest.relationshipKeyPathsForPrefetching = [\.blob] }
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
        sharedWindowLimit: Int? = nil,
        prefetchBlobs: Bool = true
    ) throws
    -> [UUID: [ClipboardItem]] {
        guard !plainIDs.isEmpty, limit > 0 else { return [:] }
        if plainIDs.count == 1, let singleID = plainIDs.first {
            return try [singleID: fetchSinglePlainBoard(
                id: singleID, limit: limit, in: context, prefetchBlobs: prefetchBlobs
            )]
        }
        let windowLimit = sharedWindowLimit ?? min(plainIDs.count * limit * 2, 5000)
        var descriptor = FetchDescriptor<ClipboardItem>(
            predicate: #Predicate { $0.collectionID != nil },
            sortBy: [SortDescriptor(\.timestamp, order: .reverse)]
        )
        descriptor.fetchLimit = windowLimit
        if prefetchBlobs { descriptor.relationshipKeyPathsForPrefetching = [\.blob] }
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
                buckets[boardID] = try fetchSinglePlainBoard(
                    id: boardID, limit: limit, in: context, prefetchBlobs: prefetchBlobs
                )
            }
        }
        return buckets
    }

    private static func fetchSinglePlainBoard(
        id: UUID, limit: Int, in context: ModelContext, prefetchBlobs: Bool
    ) throws
    -> [ClipboardItem] {
        var newest = FetchDescriptor<ClipboardItem>(
            predicate: #Predicate { $0.collectionID == id },
            sortBy: [SortDescriptor(\.timestamp, order: .reverse)]
        )
        newest.fetchLimit = limit
        if prefetchBlobs { newest.relationshipKeyPathsForPrefetching = [\.blob] }
        return try context.fetch(newest)
    }
}
