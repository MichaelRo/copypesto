// SPDX-License-Identifier: MIT
import Foundation
import SwiftData

/// Opens a clip's decrypted payload off the main actor under `StoreMutationGate`, re-checking security invariants
/// (expiry, locked collections, kept concealed copies, secrets, Always Cover/NSFW, pending analysis) at fulfillment
/// time so lazy drag and share providers never leak plaintext across History Lock, Clear History, Hide, or deletion.
public enum SealedClipLoader {
    public struct Policy: Sendable {
        public var lockedCollectionIDs: Set<UUID>
        public var requiresNonSecret: Bool
        /// The content hash a shown secret had when it was shown. The store can hold newer text than the screen does.
        public var shownContentHash: String?
        public var nsfwMode: NSFWMode
        public var isNSFWRevealed: Bool
        public var rejectsCredentials: Bool

        public init(
            lockedCollectionIDs: Set<UUID>,
            requiresNonSecret: Bool = false,
            shownContentHash: String? = nil,
            nsfwMode: NSFWMode = .blur,
            isNSFWRevealed: Bool = false,
            rejectsCredentials: Bool = true
        ) {
            self.lockedCollectionIDs = lockedCollectionIDs
            self.requiresNonSecret = requiresNonSecret
            self.shownContentHash = shownContentHash
            self.nsfwMode = nsfwMode
            self.isNSFWRevealed = isNSFWRevealed
            self.rejectsCredentials = rejectsCredentials
        }
    }

    public struct LoadedClip: Sendable, Equatable {
        public let type: ClipboardType
        public let mimeType: String?
        public let payload: Data

        public init(type: ClipboardType, mimeType: String?, payload: Data) {
            self.type = type
            self.mimeType = mimeType
            self.payload = payload
        }
    }

    private struct DTO {
        let type: ClipboardType
        let mimeType: String?
        let ciphertext: Data?
        let nonce: Data?
        let aad: Data?
        let previewFallback: Data?
    }

    @concurrent
    public static func load(
        itemID: UUID,
        container: ModelContainer,
        policy: Policy
    ) async
    -> LoadedClip? {
        loadSynchronously(itemID: itemID, container: container, policy: policy)
    }

    /// Synchronous counterpart for AppKit `NSPasteboardItemDataProvider` callbacks, sharing the exact same
    /// `StoreMutationGate` read lock, detached external-blob copy, and live `Policy` enforcement.
    public nonisolated static func loadSynchronously(
        itemID: UUID,
        container: ModelContainer,
        policy: Policy
    )
    -> LoadedClip? {
        guard let dto = fetchDTO(itemID, in: container, policy: policy) else { return nil }
        if let ciphertext = dto.ciphertext, let nonce = dto.nonce {
            guard let payload = try? BlobEncryption().decrypt(
                .init(ciphertext: ciphertext, nonce: nonce),
                associatedData: dto.aad
            ) else { return nil }
            return LoadedClip(type: dto.type, mimeType: dto.mimeType, payload: payload)
        }
        guard let fallback = dto.previewFallback, !fallback.isEmpty else { return nil }
        return LoadedClip(type: dto.type, mimeType: dto.mimeType, payload: fallback)
    }

    /// Re-verifies a persisted `.file` clip at drag fulfillment time so deleted, expired, remote, locked-collection, or
    /// newly covered file clips never leak local paths.
    @concurrent
    public static func verifiedLocalFileURLs(
        itemID: UUID,
        container: ModelContainer,
        policy: Policy
    ) async
    -> [URL]? {
        verifiedLocalFileURLsSynchronously(itemID: itemID, container: container, policy: policy)
    }

    public nonisolated static func verifiedLocalFileURLsSynchronously(
        itemID: UUID,
        container: ModelContainer,
        policy: Policy
    )
    -> [URL]? {
        StoreMutationGate.withReadLock(for: container) {
            autoreleasepool {
                let context = ModelContext(container)
                var descriptor = FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.id == itemID })
                descriptor.fetchLimit = 1
                guard let item = try? context.fetch(descriptor).first,
                      item.type == .file,
                      !item.isRemote, item.syncOrigin == nil,
                      permits(item, policy: policy) else { return nil }
                let urls = FileClip.urls(from: item.displayPreviewText)
                return urls.isEmpty ? nil : urls
            }
        }
    }

    private nonisolated static func permits(_ item: ClipboardItem, policy: Policy) -> Bool {
        guard item.timedExpiry.map({ $0 > .now }) != false, !item.analysisPending else { return false }
        if let collectionID = item.collectionID, policy.lockedCollectionIDs.contains(collectionID) {
            return false
        }
        if policy.rejectsCredentials, item.isKeptConcealedCopy {
            return false
        }
        if item.sensitivityRaw != nil {
            if policy.requiresNonSecret { return false }
            if let shown = policy.shownContentHash, item.contentHash != shown { return false }
        }
        if item.isCoveredByContentFilter(in: policy.nsfwMode), !policy.isNSFWRevealed {
            return false
        }
        return true
    }

    private nonisolated static func fetchDTO(
        _ id: UUID, in container: ModelContainer, policy: Policy
    )
    -> DTO? {
        StoreMutationGate.withReadLock(for: container) {
            autoreleasepool {
                let context = ModelContext(container)
                var descriptor = FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.id == id })
                descriptor.fetchLimit = 1
                descriptor.relationshipKeyPathsForPrefetching = [\.blob]
                guard let item = try? context.fetch(descriptor).first,
                      permits(item, policy: policy) else { return nil }
                if let blob = item.blob, !blob.aadBound || blob.item != nil {
                    return DTO(
                        type: item.type,
                        mimeType: item.mimeType,
                        ciphertext: StoreMutationGate.copyDetached(blob.encryptedData),
                        nonce: StoreMutationGate.copyDetached(blob.nonceData),
                        aad: blob.associatedData,
                        previewFallback: nil
                    )
                }
                guard item.type != .image, !item.displayPreviewText.isEmpty else { return nil }
                return DTO(
                    type: item.type,
                    mimeType: item.mimeType,
                    ciphertext: nil,
                    nonce: nil,
                    aad: nil,
                    previewFallback: Data(item.displayPreviewText.utf8)
                )
            }
        }
    }
}
