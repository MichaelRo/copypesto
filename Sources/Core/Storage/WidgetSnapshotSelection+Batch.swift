// SPDX-License-Identifier: MIT
import Foundation
import SwiftData
import Synchronization

public extension WidgetSnapshotSelection {
    /// Async entry point that routes uncached picture thumbnails through `MediaDecoding.current` (sandboxed
    /// `PestoImageDecoder.xpc` on macOS) in strict priority order and bounded batches without holding a
    /// `ModelContext` across awaits.
    static func snapshotAsync(
        in container: ModelContainer, now: Date, theme: WidgetSnapshot.Theme, previous: WidgetSnapshot? = nil,
        recognizedTexts: RecognizedTextStore = RecognizedTextStore(),
        sourceApp: @escaping @Sendable (ClipboardItem) -> SourceAppLook = { $0.sourceAppLook },
        lockedCollections: Set<UUID>,
        decoder: (any MediaDecodeBackend)? = nil,
        source: @escaping @Sendable (ClipboardItem) -> String?
    ) async throws
        -> WidgetSnapshot
    {
        let inputs = AsyncSnapshotInputs(
            now: now, theme: theme, previous: previous, recognizedTexts: recognizedTexts,
            sourceApp: sourceApp, lockedCollections: lockedCollections, source: source
        )
        let plan = try prepareAsyncSnapshot(in: container, inputs: inputs)
        let imageIDs = plan.snapshot.allClips.filter { $0.kind == .image }.map(\.id)
        guard !imageIDs.isEmpty else { return plan.snapshot }
        let kept = previous?.allThumbnails ?? [:]
        let mediaDecoder = decoder ?? MediaDecoding.current
        let resolved = try await resolveAsyncThumbnails(
            imageIDs: imageIDs,
            kept: kept,
            container: container,
            lockedCollections: lockedCollections,
            decoder: mediaDecoder
        )
        return plan.snapshot.attachingThumbnails(resolved)
    }
}

extension WidgetSnapshotSelection {
    struct SyncImageDTO {
        let id: UUID
        let ciphertext: Data
        let nonce: Data
        let aad: Data?
        let keepsTransparency: Bool
    }

    private struct AsyncSnapshotInputs {
        let now: Date
        let theme: WidgetSnapshot.Theme
        let previous: WidgetSnapshot?
        let recognizedTexts: RecognizedTextStore
        let sourceApp: (ClipboardItem) -> SourceAppLook
        let lockedCollections: Set<UUID>
        let source: (ClipboardItem) -> String?
    }

    private struct AsyncSnapshotPlan {
        let snapshot: WidgetSnapshot
    }

    private struct SealedImageDTO {
        let ciphertext: Data
        let nonce: Data
        let aad: Data?
        let keepsTransparency: Bool
    }

    /// Resolves thumbnails in strict priority order (`clips` -> `pinned` -> `collectionClips`) so newly copied
    /// images are never starved by older cached thumbnails, decoding uncached images in bounded batches of 4.
    private static func resolveAsyncThumbnails(
        imageIDs: [UUID],
        kept: [UUID: Data],
        container: ModelContainer,
        lockedCollections: Set<UUID>,
        decoder: any MediaDecodeBackend
    ) async throws
    -> [UUID: Data] {
        var remaining = WidgetSnapshotPolicy.maxThumbnailTotalBytes
        var accepted: [UUID: Data] = [:]
        var cursor = 0
        let batchSize = 4
        while cursor < imageIDs.count, remaining > 0 {
            try Task.checkCancellation()
            let id = imageIDs[cursor]
            if let cached = kept[id] {
                if cached.count <= WidgetSnapshotPolicy.maxThumbnailBytes, cached.count <= remaining {
                    accepted[id] = cached
                    remaining -= cached.count
                }
                cursor += 1
                continue
            }
            var batch: [UUID] = []
            var scan = cursor
            while scan < imageIDs.count, batch.count < batchSize {
                let candidate = imageIDs[scan]
                if kept[candidate] == nil {
                    batch.append(candidate)
                } else if !batch.isEmpty {
                    break
                }
                scan += 1
            }
            let decoded = await decodeAsyncBatch(
                batch, container: container, lockedCollections: lockedCollections, decoder: decoder
            )
            try Task.checkCancellation()
            for batchID in batch where remaining > 0 {
                guard let thumb = decoded[batchID],
                      thumb.count <= WidgetSnapshotPolicy.maxThumbnailBytes,
                      thumb.count <= remaining else { continue }
                accepted[batchID] = thumb
                remaining -= thumb.count
            }
            cursor += batch.count
        }
        return accepted
    }

    private static func decodeAsyncBatch(
        _ ids: [UUID],
        container: ModelContainer,
        lockedCollections: Set<UUID>,
        decoder: any MediaDecodeBackend
    ) async
    -> [UUID: Data] {
        await withTaskGroup(of: (UUID, Data?).self, returning: [UUID: Data].self) { group in
            for id in ids {
                group.addTask {
                    await (id, decodeAsyncThumbnail(
                        id: id, container: container, lockedCollections: lockedCollections, decoder: decoder
                    ))
                }
            }
            var collected: [UUID: Data] = [:]
            for await (id, thumb) in group {
                if let thumb { collected[id] = thumb }
            }
            return collected
        }
    }

    private static func decodeAsyncThumbnail(
        id: UUID,
        container: ModelContainer,
        lockedCollections: Set<UUID>,
        decoder: any MediaDecodeBackend
    ) async
    -> Data? {
        guard !Task.isCancelled,
              let payload = fetchImagePayload(id: id, in: container, lockedCollections: lockedCollections) else
        {
            return nil
        }
        return await decoder.snapshotThumbnail(
            from: payload.data,
            maxPixel: WidgetSnapshotPolicy.thumbnailMaxPixel,
            maxBytes: WidgetSnapshotPolicy.maxThumbnailBytes,
            keepsTransparency: payload.keepsTransparency
        )
    }

    private static func prepareAsyncSnapshot(
        in container: ModelContainer, inputs: AsyncSnapshotInputs
    ) throws
        -> AsyncSnapshotPlan
    {
        try StoreMutationGate.withReadLock(for: container) {
            try autoreleasepool {
                let context = ModelContext(container)
                let keptAnimated = Dictionary(
                    (inputs.previous?.allClips ?? []).map { ($0.id, $0.isAnimated) },
                    uniquingKeysWith: { first, _ in first }
                )
                let ocrKey = inputs.recognizedTexts.loadKey()
                let reader = Reader(
                    source: inputs.source,
                    thumbnail: { _ in nil },
                    fullText: { item in
                        item.byteSize <= WidgetSnapshotPolicy.maxFullTextBytes ? item.blob?.decryptedText() : nil
                    },
                    recognizedText: { item in
                        guard item.type == .image, inputs.recognizedTexts.exists(for: item.id) else { return nil }
                        return ocrKey.map { inputs.recognizedTexts.load(for: item.id, using: $0) }
                            ?? inputs.recognizedTexts.load(for: item.id)
                    },
                    sourceApp: inputs.sourceApp,
                    isAnimated: { item in
                        guard item.type == .image else { return false }
                        if let cached = keptAnimated[item.id] { return cached }
                        if let known = item.uncachedMetadata.isAnimated { return known }
                        return item.blob?.mimeType == "com.compuserve.gif" || item.blob?.mimeType == "public.gif"
                    }
                )
                let base = try snapshot(
                    in: context,
                    now: inputs.now,
                    theme: inputs.theme,
                    reader: reader,
                    lockedCollections: inputs.lockedCollections
                )
                return AsyncSnapshotPlan(snapshot: base)
            }
        }
    }

    private static func fetchImagePayload(
        id: UUID,
        in container: ModelContainer,
        lockedCollections: Set<UUID>
    )
    -> (data: Data, keepsTransparency: Bool)? {
        let dto: SealedImageDTO? = StoreMutationGate.withReadLock(for: container) {
            autoreleasepool { () -> SealedImageDTO? in
                let context = ModelContext(container)
                var descriptor = FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.id == id })
                descriptor.fetchLimit = 1
                descriptor.relationshipKeyPathsForPrefetching = [\.blob]
                guard let item = (try? context.fetch(descriptor))?.first,
                      isEligible(item, locked: lockedCollections),
                      let blob = item.blob else { return nil }
                return SealedImageDTO(
                    ciphertext: StoreMutationGate.copyDetached(blob.encryptedData),
                    nonce: StoreMutationGate.copyDetached(blob.nonceData),
                    aad: blob.associatedData,
                    keepsTransparency: item.uncachedMetadata.pictureSignals?.hasTransparency == true
                )
            }
        }
        guard let dto else { return nil }
        let envelope = BlobEncryption.EncryptedEnvelope(ciphertext: dto.ciphertext, nonce: dto.nonce)
        guard let data = try? BlobEncryption().decrypt(envelope, associatedData: dto.aad) else { return nil }
        return (data, dto.keepsTransparency)
    }

    /// Resolves thumbnails synchronously in strict priority order (`clips` -> `pinned` -> `collectionClips`),
    /// detaching and decoding uncached blobs in bounded batches of 6 so RAM stays bounded and new clips win.
    static func resolveSyncThumbnails(
        for base: WidgetSnapshot,
        kept: [UUID: Data],
        imageItemsByID: [UUID: ClipboardItem]
    )
    -> [UUID: Data] {
        let imageIDs = base.allClips.filter { $0.kind == .image }.map(\.id)
        guard !imageIDs.isEmpty else { return [:] }
        var remaining = WidgetSnapshotPolicy.maxThumbnailTotalBytes
        var accepted: [UUID: Data] = [:]
        var cursor = 0
        let batchSize = 6
        while cursor < imageIDs.count, remaining > 0 {
            let id = imageIDs[cursor]
            if let cached = kept[id] {
                if cached.count <= WidgetSnapshotPolicy.maxThumbnailBytes, cached.count <= remaining {
                    accepted[id] = cached
                    remaining -= cached.count
                }
                cursor += 1
                continue
            }
            var batchDTOs: [SyncImageDTO] = []
            var batchCount = 0
            while cursor + batchCount < imageIDs.count, batchCount < batchSize {
                let candidateID = imageIDs[cursor + batchCount]
                if kept[candidateID] != nil { break }
                if let item = imageItemsByID[candidateID], let blob = item.blob {
                    batchDTOs.append(SyncImageDTO(
                        id: candidateID,
                        ciphertext: StoreMutationGate.copyDetached(blob.encryptedData),
                        nonce: StoreMutationGate.copyDetached(blob.nonceData),
                        aad: blob.associatedData,
                        keepsTransparency: item.uncachedMetadata.pictureSignals?.hasTransparency == true
                    ))
                }
                batchCount += 1
            }
            let decoded = decodeThumbnailsInParallel(batchDTOs)
            for dto in batchDTOs where remaining > 0 {
                guard let thumb = decoded[dto.id],
                      thumb.count <= WidgetSnapshotPolicy.maxThumbnailBytes,
                      thumb.count <= remaining else { continue }
                accepted[dto.id] = thumb
                remaining -= thumb.count
            }
            cursor += batchCount
        }
        return accepted
    }

    private static func decodeThumbnailsInParallel(_ pending: [SyncImageDTO]) -> [UUID: Data] {
        guard !pending.isEmpty else { return [:] }
        let encryption = BlobEncryption()
        let results = Mutex<[UUID: Data]>([:])
        let count = pending.count
        if count == 1 {
            if let thumb = decodeSingleThumbnail(pending[0], encryption: encryption) {
                results.withLock { $0[pending[0].id] = thumb }
            }
        } else {
            DispatchQueue.concurrentPerform(iterations: count) { index in
                guard let thumb = decodeSingleThumbnail(pending[index], encryption: encryption) else { return }
                results.withLock { $0[pending[index].id] = thumb }
            }
        }
        return results.withLock { $0 }
    }

    private static func decodeSingleThumbnail(_ dto: SyncImageDTO, encryption: BlobEncryption) -> Data? {
        let envelope = BlobEncryption.EncryptedEnvelope(ciphertext: dto.ciphertext, nonce: dto.nonce)
        guard let data = try? encryption.decrypt(envelope, associatedData: dto.aad) else { return nil }
        return ImageDownsampler.snapshotThumbnail(
            from: data,
            maxPixel: WidgetSnapshotPolicy.thumbnailMaxPixel,
            maxBytes: WidgetSnapshotPolicy.maxThumbnailBytes,
            keepsTransparency: dto.keepsTransparency
        )
    }

    /// Reads up to `collectionScanLimit` newest eligible clips per requested plain collection in one timestamp-sorted
    /// pass when possible, falling back per board only if other collections crowded the shared window.
    static func fetchPlainCollectionWindowsBatched(
        plainIDs: Set<UUID>,
        in context: ModelContext,
        locked: Set<UUID>
    ) throws
    -> [UUID: [ClipboardItem]] {
        guard !plainIDs.isEmpty else { return [:] }
        let limit = WidgetSnapshotPolicy.collectionScanLimit
        if plainIDs.count == 1, let boardID = plainIDs.first {
            let eligible = try fetchSingleCollectionWindow(boardID: boardID, limit: limit, in: context, locked: locked)
            return [boardID: eligible]
        }
        let windowLimit = min(plainIDs.count * limit * 2, 4000)
        var descriptor = FetchDescriptor<ClipboardItem>(
            predicate: #Predicate { $0.collectionID != nil },
            sortBy: [SortDescriptor(\.timestamp, order: .reverse)]
        )
        descriptor.fetchLimit = windowLimit
        descriptor.relationshipKeyPathsForPrefetching = [\.blob]
        let fetched = try context.fetch(descriptor)

        var rawCounts: [UUID: Int] = [:]
        var windows: [UUID: [ClipboardItem]] = [:]
        windows.reserveCapacity(plainIDs.count)
        var fullCount = 0
        for item in fetched {
            guard let boardID = item.collectionID, plainIDs.contains(boardID) else { continue }
            let seen = rawCounts[boardID] ?? 0
            guard seen < limit else { continue }
            rawCounts[boardID] = seen + 1
            if isEligible(item, locked: locked) {
                windows[boardID, default: []].append(item)
            }
            if seen + 1 == limit {
                fullCount += 1
                if fullCount == plainIDs.count { break }
            }
        }

        if fetched.count >= windowLimit {
            for boardID in plainIDs where (rawCounts[boardID] ?? 0) < limit {
                windows[boardID] = try fetchSingleCollectionWindow(
                    boardID: boardID, limit: limit, in: context, locked: locked
                )
            }
        }
        return windows
    }

    static func fetchSingleCollectionWindow(
        boardID: UUID, limit: Int, in context: ModelContext, locked: Set<UUID>
    ) throws
    -> [ClipboardItem] {
        var newest = FetchDescriptor<ClipboardItem>(
            predicate: #Predicate { $0.collectionID == boardID },
            sortBy: [SortDescriptor(\.timestamp, order: .reverse)]
        )
        newest.fetchLimit = limit
        newest.relationshipKeyPathsForPrefetching = [\.blob]
        return try context.fetch(newest).filter { isEligible($0, locked: locked) }
    }
}
