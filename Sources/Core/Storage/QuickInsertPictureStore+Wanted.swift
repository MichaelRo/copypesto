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
        let container = context.container
        return listed(in: set).compactMap { entry -> Wanted? in
            guard let revision = entry.thumbnailRevision else { return nil }
            let id = entry.id
            return Wanted(id: id, revision: revision) {
                guard let dto = fetchSealedPictureDTO(id: id, in: container),
                      let plain = try? BlobEncryption().decrypt(
                          .init(ciphertext: dto.ciphertext, nonce: dto.nonce),
                          associatedData: dto.aad
                      ) else { return nil }
                return ImageDownsampler.shareablePicture(
                    from: plain, maxBytes: QuickInsertPictureStore.maxPictureBytes,
                    keepsTransparency: dto.keepsTransparency
                )
            }
        }
    }

    private struct SealedPictureDTO {
        let ciphertext: Data
        let nonce: Data
        let aad: Data?
        let keepsTransparency: Bool
    }

    private static func fetchSealedPictureDTO(id: UUID, in container: ModelContainer) -> SealedPictureDTO? {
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
                return SealedPictureDTO(
                    ciphertext: StoreMutationGate.copyDetached(blob.encryptedData),
                    nonce: StoreMutationGate.copyDetached(blob.nonceData),
                    aad: blob.associatedData,
                    keepsTransparency: item.metadata.pictureSignals?.hasTransparency == true
                )
            }
        }
    }
}
