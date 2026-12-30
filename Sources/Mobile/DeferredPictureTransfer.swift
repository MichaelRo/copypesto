// SPDX-License-Identifier: MIT
import CoreTransferable
import Foundation
import PestoCore
import SwiftData
import UniformTypeIdentifiers

/// A picture or PDF clip handed to Share from the detail: the original is opened only when a share is chosen,
/// re-checking History Lock, Collection Lock, and concealment invariants at export time.
struct DeferredPictureTransfer: Transferable {
    struct Missing: Error {}

    let itemID: UUID
    let container: ModelContainer
    var isGIF = false
    var isPDF = false
    var allowsNSFW = false
    var isHistoryLocked: @MainActor @Sendable () -> Bool = { false }

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .pdf) { transfer in
            try await transfer.loadBytes()
        }
        .exportingCondition { $0.isPDF }
        DataRepresentation(exportedContentType: .gif) { transfer in
            try await transfer.loadBytes()
        }
        .exportingCondition { $0.isGIF && !$0.isPDF }
        DataRepresentation(exportedContentType: .image) { transfer in
            try await transfer.loadBytes()
        }
        .exportingCondition { !$0.isPDF }
    }

    private func loadBytes() async throws -> Data {
        let lockedHistory = await MainActor.run { isHistoryLocked() }
        guard !lockedHistory else { throw Missing() }
        let lockedCollections = await MainActor.run { LockedCollections.current() }
        let policy = SealedClipLoader.Policy(
            lockedCollectionIDs: lockedCollections,
            requiresNonSecret: true,
            allowsNSFW: allowsNSFW,
            rejectsCredentials: true
        )
        guard let loaded = await SealedClipLoader.load(itemID: itemID, container: container, policy: policy),
              !loaded.payload.isEmpty else { throw Missing() }
        return loaded.payload
    }
}
