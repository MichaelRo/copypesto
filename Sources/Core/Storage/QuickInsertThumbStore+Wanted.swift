// SPDX-License-Identifier: MIT
import Foundation
import SwiftData

public extension QuickInsertThumbStore {
    /// The pictures `set` lists that have a revision, in the set's order, each thumbnail made from the clip's picture
    /// only when it is asked for. Phase A reads detached ciphertext under `StoreMutationGate`; Phase B decrypts and
    /// downsamples off the gate without blocking deletes or Clear History.
    static func wanted(for set: QuickInsertSet, in context: ModelContext) -> [Wanted] {
        let container = context.container
        return set.entries.compactMap { entry -> Wanted? in
            guard entry.kind == .image, let revision = entry.thumbnailRevision else { return nil }
            let id = entry.id
            return Wanted(id: id, revision: revision) {
                guard let dto = fetchSealedImageDTO(id: id, in: container),
                      let plain = try? BlobEncryption().decrypt(
                          .init(ciphertext: dto.ciphertext, nonce: dto.nonce),
                          associatedData: dto.aad
                      ) else { return nil }
                return ImageDownsampler.snapshotThumbnail(
                    from: plain, maxPixel: QuickInsertPolicy.thumbnailMaxPixel,
                    maxBytes: QuickInsertPolicy.maxThumbnailBytes,
                    keepsTransparency: dto.keepsTransparency
                )
            }
        }
    }

    private struct SealedImageDTO {
        let ciphertext: Data
        let nonce: Data
        let aad: Data?
        let keepsTransparency: Bool
    }

    private static func fetchSealedImageDTO(id: UUID, in container: ModelContainer) -> SealedImageDTO? {
        StoreMutationGate.withReadLock(for: container) {
            autoreleasepool {
                let fresh = ModelContext(container)
                var descriptor = FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.id == id })
                descriptor.fetchLimit = 1
                descriptor.relationshipKeyPathsForPrefetching = [\.blob]
                guard let item = try? fresh.fetch(descriptor).first,
                      item.type == .image,
                      let blob = item.blob,
                      !blob.aadBound || blob.item != nil else { return nil }
                return SealedImageDTO(
                    ciphertext: StoreMutationGate.copyDetached(blob.encryptedData),
                    nonce: StoreMutationGate.copyDetached(blob.nonceData),
                    aad: blob.associatedData,
                    keepsTransparency: item.metadata.pictureSignals?.hasTransparency == true
                )
            }
        }
    }
}
