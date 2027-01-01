// SPDX-License-Identifier: MIT
import Foundation
import PestoCore
import SwiftData
import UniformTypeIdentifiers

/// A clip's real content, opened from its sealed blob, in the form the clipboard, Share and a drag hand out. A file
/// clip has none here: it holds the file's place on the device that copied it, which nothing on this one can open.
enum ClipContent: Equatable {
    case text(String)
    case link(URL, text: String)
    case picture(Data, typeIdentifier: String)

    static func make(type: ClipboardType, payload: Data, mimeType: String?) -> ClipContent? {
        if type == .image {
            guard !payload.isEmpty else { return nil }
            let identifier = if payload.isGIF {
                UTType.gif.identifier
            } else {
                mimeType.flatMap { UTType($0) ?? UTType(mimeType: $0) }?.identifier ?? UTType.png.identifier
            }
            return .picture(payload, typeIdentifier: identifier)
        }
        guard type != .file, let text = String(data: payload, encoding: .utf8), !text.isEmpty else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if type == .url, let url = URL(string: trimmed), url.scheme != nil {
            return .link(url, text: text)
        }
        return .text(text)
    }

    @MainActor
    static func of(_ item: ClipboardItem) -> ClipContent? {
        guard item.timedExpiry.map({ $0 > .now }) != false, let payload = item.blob?.decryptedData() else { return nil }
        return make(type: item.type, payload: payload, mimeType: item.mimeType)
    }

    /// The clip opened on an ephemeral context under `StoreMutationGate`, off the main actor, so a large clip never
    /// holds up the sheet or races with concurrent deletions.
    @concurrent
    static func load(itemID: UUID, container: ModelContainer) async -> ClipContent? {
        guard let dto = fetchSealedClipDTO(itemID, in: container),
              let payload = try? BlobEncryption().decrypt(
                  .init(ciphertext: dto.ciphertext, nonce: dto.nonce),
                  associatedData: dto.aad
              ) else { return nil }
        return make(type: dto.type, payload: payload, mimeType: dto.mimeType)
    }

    /// The clip's decrypted bytes, for the text a shown secret reveals: only while the store still holds the text that
    /// was shown (`contentHash`), which a sync may have replaced before this context hears of it.
    @concurrent
    static func payload(itemID: UUID, contentHash: String? = nil, container: ModelContainer) async -> Data? {
        guard let dto = fetchSealedClipDTO(itemID, contentHash: contentHash, in: container) else { return nil }
        return try? BlobEncryption().decrypt(
            .init(ciphertext: dto.ciphertext, nonce: dto.nonce),
            associatedData: dto.aad
        )
    }

    private struct SealedClipDTO {
        let type: ClipboardType
        let mimeType: String?
        let ciphertext: Data
        let nonce: Data
        let aad: Data?
    }

    private nonisolated static func fetchSealedClipDTO(
        _ id: UUID, contentHash: String? = nil, in container: ModelContainer
    )
    -> SealedClipDTO? {
        StoreMutationGate.withReadLock(for: container) {
            autoreleasepool {
                let context = ModelContext(container)
                var descriptor = FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.id == id })
                descriptor.fetchLimit = 1
                descriptor.relationshipKeyPathsForPrefetching = [\.blob]
                guard let item = try? context.fetch(descriptor).first,
                      item.timedExpiry.map({ $0 > .now }) != false,
                      contentHash == nil || item.contentHash == contentHash,
                      let blob = item.blob,
                      !blob.aadBound || blob.item != nil else { return nil }
                return SealedClipDTO(
                    type: item.type,
                    mimeType: item.mimeType,
                    ciphertext: StoreMutationGate.copyDetached(blob.encryptedData),
                    nonce: StoreMutationGate.copyDetached(blob.nonceData),
                    aad: blob.associatedData
                )
            }
        }
    }

    var plainText: String? {
        switch self {
        case let .text(text), let .link(_, text): text
        case .picture: nil
        }
    }
}
