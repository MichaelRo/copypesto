// SPDX-License-Identifier: MIT
import Foundation
import os
import SwiftData

public extension StorageService {
    private static let similarityLogger = Logger(subsystem: AppIdentity.logSubsystem, category: "Similarity")

    /// How many clips look like `id`, itself included, once three or more do (a family worth a snippet).
    static let minimumFamilySize = 3

    /// Text over this many bytes is never signed, so the length of a huge copy is never counted.
    static let maxSignedBytes = 8000

    /// Signs a new clip after its card is on the shelf. Everything about it stays on the Mac: the signature is sealed
    /// with the clip's metadata, and only the in-memory index reads it back (ADR 0016).
    func noteSignature(of item: ClipboardItem, text: String) {
        guard isSignable(item, text: text), let signature = TextSignature.make(from: text) else { return }
        item.updateMetadata { $0.signature = signature.values }
        do {
            try saveOrRollback()
            similarity.insert(signature, for: item.id)
        } catch {
            Self.similarityLogger.error("could not store a signature: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// The other clips that look like `id` (at least `threshold` alike), most alike first.
    func lookalikes(of id: UUID, threshold: Double = 0.5) -> [SimilarityIndex.Match] {
        guard let signature = signature(of: id) else { return [] }
        return similarity.matches(for: signature, threshold: threshold, excluding: id)
    }

    /// The texts of the clips that look like `id`, itself included, for turning them into one snippet. Nil when they
    /// are
    /// too few to be a family.
    func familyTexts(of id: UUID) -> [String]? {
        let ids = lookalikes(of: id).map(\.id) + [id]
        guard ids.count >= Self.minimumFamilySize,
              let items = try? modelContext.fetch(FetchDescriptor<ClipboardItem>(
                  predicate: #Predicate { ids.contains($0.id) && $0.sensitivityRaw == nil }
              )) else { return nil }
        return items
            .sorted { $0.id.uuidString < $1.id.uuidString }
            .compactMap { $0.blob?.decryptedData().flatMap { String(data: $0, encoding: .utf8) } }
    }

    private struct SealedMetadataDTO {
        let id: UUID
        let ciphertext: Data
        let nonce: Data
        let aad: Data?
    }

    private struct SealedMetadataPage {
        let dtos: [SealedMetadataDTO]
        let fetchedCount: Int
        let nextCursor: Date?
        let nextSkipping: Set<UUID>
    }

    /// Loads stored signatures in keyset-paginated batches using an ephemeral `ModelContext` and two-phase DTO
    /// decryption (never decrypting or mutating `PreviewTextCache` inside `StoreMutationGate.withReadLock`), and
    /// discards any ID deleted, secreted, or edited while paging yielded.
    func loadSimilarityIndex(force: Bool = true) async throws {
        guard !Task.isCancelled else { return }
        if !force, hasLoadedSimilarityIndex { return }
        similarityEpoch &+= 1
        let epoch = similarityEpoch
        similarity.beginLoad()
        hasLoadedSimilarityIndex = false
        let pageSize = 250
        var cursor: Date?
        var excluding: Set<UUID> = []
        var entries: [(id: UUID, signature: TextSignature)] = []
        let crypto = BlobEncryption()
        let decoder = JSONDecoder()
        while !Task.isCancelled, epoch == similarityEpoch {
            let limit = max(pageSize, excluding.count + pageSize)
            let page = try fetchSealedMetadataPage(cursor: cursor, excluding: excluding, limit: limit)
            for dto in page.dtos {
                guard let plain = try? crypto.decrypt(
                    .init(ciphertext: dto.ciphertext, nonce: dto.nonce),
                    associatedData: dto.aad
                ),
                    let meta = try? decoder.decode(ItemMetadata.self, from: plain),
                    let values = meta.signature, values.count == TextSignature.width else { continue }
                entries.append((dto.id, TextSignature(values: values)))
            }
            if page.fetchedCount < limit || page.dtos.isEmpty { break }
            cursor = page.nextCursor
            excluding = page.nextSkipping
            await Task.yield()
        }
        guard epoch == similarityEpoch else { return }
        guard !Task.isCancelled else {
            similarity.removeAll()
            hasLoadedSimilarityIndex = false
            return
        }
        similarity.finishLoad(entries)
        hasLoadedSimilarityIndex = true
    }

    private func fetchSealedMetadataPage(
        cursor: Date?,
        excluding skipIDs: Set<UUID>,
        limit: Int
    ) throws
    -> SealedMetadataPage {
        let bound = cursor ?? Date.distantFuture
        return try StoreMutationGate.withReadLock(for: modelContainer) {
            try autoreleasepool {
                let ephemeral = ModelContext(modelContainer)
                var descriptor = FetchDescriptor<ClipboardItem>(
                    predicate: #Predicate {
                        $0.metadataCiphertext != nil && $0.sensitivityRaw == nil && !$0.isNSFW
                            && $0.timestamp <= bound
                    },
                    sortBy: [SortDescriptor(\.timestamp, order: .reverse)]
                )
                descriptor.fetchLimit = limit
                let batch = try ephemeral.fetch(descriptor)
                var dtos: [SealedMetadataDTO] = []
                dtos.reserveCapacity(batch.count)
                var lastTimestamp = cursor
                var seenAtLast = skipIDs
                for item in batch where !skipIDs.contains(item.id) {
                    if item.timestamp != lastTimestamp {
                        lastTimestamp = item.timestamp
                        seenAtLast = item.timestamp == cursor ? skipIDs : []
                    }
                    seenAtLast.insert(item.id)
                    guard let cipher = item.metadataCiphertext, let nonce = item.metadataNonce else { continue }
                    dtos.append(SealedMetadataDTO(
                        id: item.id,
                        ciphertext: StoreMutationGate.copyDetached(cipher),
                        nonce: StoreMutationGate.copyDetached(nonce),
                        aad: BlobEncryption.associatedData(itemID: item.id, field: .metadata)
                    ))
                }
                return SealedMetadataPage(
                    dtos: dtos,
                    fetchedCount: batch.count,
                    nextCursor: lastTimestamp,
                    nextSkipping: seenAtLast
                )
            }
        }
    }

    /// Signs up to `limit` eligible clips that have none, newest first, and returns how many were left to do. The app
    /// calls it in small steps while the Mac is idle, so a long history is indexed without anyone noticing.
    func signMissingClips(limit: Int, before cursor: Date?, excluding: Set<UUID> = []) throws -> SigningPass {
        let epoch = similarityEpoch
        guard !Task.isCancelled else {
            return SigningPass(nextCursor: cursor, skippingIDs: excluding, isFinished: false)
        }
        let batch = max(limit * 8, excluding.count + limit * 2)
        let bound = cursor ?? Date.distantFuture
        var descriptor = FetchDescriptor<ClipboardItem>(
            predicate: #Predicate {
                $0.sensitivityRaw == nil && !$0.isNSFW && $0.expiresAt == nil && !$0.analysisPending
                    && $0.byteSize <= 8000 && $0.timestamp <= bound
            },
            sortBy: [SortDescriptor(\.timestamp, order: .reverse)]
        )
        descriptor.fetchLimit = batch
        // Scan in a read-only ephemeral context inside autoreleasepool so bulk scanning never retains hundreds of
        // faulted ClipboardItem/ClipboardBlob objects in StorageService.modelContext, then persist only newly signed
        // rows on `self.modelContext` so already-registered items stay coherent and never clobber signatures (P0-6).
        let scan = try scanUnsignedClips(SigningScanRequest(
            descriptor: descriptor, cursor: cursor, excluding: excluding, limit: limit, batch: batch, epoch: epoch
        ))
        if !scan.writes.isEmpty {
            try persistSignatures(scan.writes, epoch: epoch)
        }
        return SigningPass(nextCursor: scan.nextCursor, skippingIDs: scan.nextSkipping, isFinished: scan.finished)
    }

    private struct SigningScanRequest {
        let descriptor: FetchDescriptor<ClipboardItem>
        let cursor: Date?
        let excluding: Set<UUID>
        let limit: Int
        let batch: Int
        let epoch: UInt64
    }

    private struct SigningScanResult {
        let writes: [(UUID, TextSignature)]
        let nextCursor: Date?
        let nextSkipping: Set<UUID>
        let finished: Bool
    }

    private func scanUnsignedClips(_ request: SigningScanRequest) throws -> SigningScanResult {
        try autoreleasepool {
            let scanContext = ModelContext(modelContainer)
            let items = try scanContext.fetch(request.descriptor)
            var writes: [(UUID, TextSignature)] = []
            var lastExamined: Date?
            var examinedAtLastTimestamp = request.cursor == nil ? Set<UUID>() : request.excluding
            for item in items where !request.excluding.contains(item.id) {
                if Task.isCancelled || request.epoch != similarityEpoch { break }
                if item.timestamp != lastExamined {
                    lastExamined = item.timestamp
                    examinedAtLastTimestamp = item.timestamp == request.cursor ? request.excluding : []
                }
                examinedAtLastTimestamp.insert(item.id)
                guard let meta = item.uncachedMetadataIfReadable, meta.signature == nil,
                      let data = item.blob?.decryptedData(), let text = String(data: data, encoding: .utf8),
                      isSignable(item, text: text), let signature = TextSignature.make(from: text) else { continue }
                writes.append((item.id, signature))
                if writes.count == request.limit { break }
            }
            let nextCursor = lastExamined ?? request.cursor
            let nextSkipping = nextCursor != nil ? examinedAtLastTimestamp : []
            let finished = !Task.isCancelled && request.epoch == similarityEpoch
                && items.count < request.batch && writes.count < request.limit
            return SigningScanResult(
                writes: writes, nextCursor: nextCursor, nextSkipping: nextSkipping, finished: finished
            )
        }
    }

    private func persistSignatures(_ writes: [(UUID, TextSignature)], epoch: UInt64) throws {
        guard !Task.isCancelled, epoch == similarityEpoch else { return }
        var committed: [(UUID, TextSignature)] = []
        committed.reserveCapacity(writes.count)
        for (clipID, signature) in writes {
            if Task.isCancelled || epoch != similarityEpoch { break }
            var fetchOne = FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.id == clipID })
            fetchOne.fetchLimit = 1
            guard let liveItem = try modelContext.fetch(fetchOne).first,
                  let meta = liveItem.uncachedMetadataIfReadable, meta.signature == nil else { continue }
            liveItem.updateMetadata { $0.signature = signature.values }
            committed.append((clipID, signature))
        }
        guard !committed.isEmpty else { return }
        try saveOrRollback()
        guard !Task.isCancelled, epoch == similarityEpoch else { return }
        for (clipID, signature) in committed {
            similarity.insert(signature, for: clipID)
        }
    }

    /// Where the next idle step of signing starts, and whether every clip has been looked at.
    struct SigningPass: Sendable {
        public let nextCursor: Date?
        public let skippingIDs: Set<UUID>
        public let isFinished: Bool
    }

    /// Whether `item` may be signed: ordinary text of a message's length that is not a secret, not NSFW, does not
    /// expire and is not a snippet (a saved snippet looks like the clips it came from and must not join their family).
    private func isSignable(_ item: ClipboardItem, text: String) -> Bool {
        text.utf8.count <= Self.maxSignedBytes && !text.contains("{{") && !item.isNSFW && TextSignature.isEligible(
            isTextual: item.type == .text || item.type == .code,
            isSensitive: item.sensitivityRaw != nil,
            expires: item.expiresAt != nil,
            length: text.count
        )
    }

    /// The history locked: nothing derived from clips stays in memory.
    func dropSimilarityIndex() {
        similarityEpoch &+= 1
        similarity.removeAll()
        hasLoadedSimilarityIndex = false
    }

    private func signature(of id: UUID) -> TextSignature? {
        var descriptor = FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        guard let values = try? modelContext.fetch(descriptor).first?.metadata.signature,
              values.count == TextSignature.width else { return nil }
        return TextSignature(values: values)
    }
}
