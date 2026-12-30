// SPDX-License-Identifier: MIT
import Foundation
import SwiftData

/// Opens a clip's decrypted payload off the main actor under `StoreMutationGate`, re-checking security invariants
/// (expiry, locked collections, credentials, secrets, NSFW, pending analysis) at fulfillment time so lazy drag and
/// share providers never leak plaintext across History Lock, Clear History, deletion, or secret changes.
public enum SealedClipLoader {
    public struct Policy: Sendable {
        public var lockedCollectionIDs: Set<UUID>
        public var requiresNonSecret: Bool
        public var allowsNSFW: Bool
        public var rejectsCredentials: Bool

        public init(
            lockedCollectionIDs: Set<UUID>,
            requiresNonSecret: Bool = false,
            allowsNSFW: Bool = true,
            rejectsCredentials: Bool = true
        ) {
            self.lockedCollectionIDs = lockedCollectionIDs
            self.requiresNonSecret = requiresNonSecret
            self.allowsNSFW = allowsNSFW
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
        let ciphertext: Data
        let nonce: Data
        let aad: Data?
    }

    @concurrent
    public static func load(
        itemID: UUID,
        container: ModelContainer,
        policy: Policy
    ) async
    -> LoadedClip? {
        guard let dto = fetchDTO(itemID, in: container, policy: policy),
              let payload = try? BlobEncryption().decrypt(
                  .init(ciphertext: dto.ciphertext, nonce: dto.nonce),
                  associatedData: dto.aad
              ) else { return nil }
        return LoadedClip(type: dto.type, mimeType: dto.mimeType, payload: payload)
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
                      item.timedExpiry.map({ $0 > .now }) != false,
                      !item.analysisPending else { return nil }
                if let collectionID = item.collectionID, policy.lockedCollectionIDs.contains(collectionID) {
                    return nil
                }
                if policy.rejectsCredentials,
                   item.sensitivityRaw == SensitivityCategory.credential.rawValue
                {
                    return nil
                }
                if policy.requiresNonSecret, item.sensitivityRaw != nil {
                    return nil
                }
                if !policy.allowsNSFW, item.isNSFW || item.isAlwaysCovered {
                    return nil
                }
                guard let blob = item.blob, !blob.aadBound || blob.item != nil else { return nil }
                return DTO(
                    type: item.type,
                    mimeType: item.mimeType,
                    ciphertext: StoreMutationGate.copyDetached(blob.encryptedData),
                    nonce: StoreMutationGate.copyDetached(blob.nonceData),
                    aad: blob.associatedData
                )
            }
        }
    }
}
