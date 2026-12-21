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

    /// Loads the signatures already stored into the index, a page at a time. Run at launch and at unlock.
    func loadSimilarityIndex() async throws {
        similarityEpoch &+= 1
        let epoch = similarityEpoch
        similarity.removeAll()
        var entries: [(id: UUID, signature: TextSignature)] = []
        try await forEachClip(
            matching: FetchDescriptor<ClipboardItem>(
                predicate: #Predicate { $0.metadataCiphertext != nil && $0.sensitivityRaw == nil && !$0.isNSFW }
            ),
            saves: false
        ) { item in
            guard let values = item.metadata.signature, values.count == TextSignature.width else { return }
            entries.append((item.id, TextSignature(values: values)))
        }
        guard epoch == similarityEpoch, !Task.isCancelled else {
            similarity.removeAll()
            return
        }
        similarity.insertBatch(entries)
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
        let items = try modelContext.fetch(descriptor)
        var signed = 0
        var lastExamined: Date?
        var examinedAtLastTimestamp = cursor == nil ? Set<UUID>() : excluding
        for item in items where !excluding.contains(item.id) {
            if Task.isCancelled || epoch != similarityEpoch { break }
            if item.timestamp != lastExamined {
                lastExamined = item.timestamp
                examinedAtLastTimestamp = item.timestamp == cursor ? excluding : []
            }
            examinedAtLastTimestamp.insert(item.id)
            guard item.metadata.signature == nil, !item.metadataIsUnreadable,
                  let data = item.blob?.decryptedData(), let text = String(data: data, encoding: .utf8),
                  isSignable(item, text: text), let signature = TextSignature.make(from: text) else { continue }
            item.updateMetadata { $0.signature = signature.values }
            if epoch == similarityEpoch, !Task.isCancelled {
                similarity.insert(signature, for: item.id)
            }
            signed += 1
            if signed == limit { break }
        }
        try saveOrRollback()
        let nextCursor = lastExamined ?? cursor
        let nextSkipping = nextCursor != nil ? examinedAtLastTimestamp : []
        return SigningPass(
            nextCursor: nextCursor,
            skippingIDs: nextSkipping,
            isFinished: !Task.isCancelled && epoch == similarityEpoch && items.count < batch && signed < limit
        )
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
    }

    private func signature(of id: UUID) -> TextSignature? {
        var descriptor = FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        guard let values = try? modelContext.fetch(descriptor).first?.metadata.signature,
              values.count == TextSignature.width else { return nil }
        return TextSignature(values: values)
    }
}
