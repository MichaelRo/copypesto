// SPDX-License-Identifier: MIT
import CoreTransferable
import Foundation
import PestoCore
import SwiftData
import UniformTypeIdentifiers

/// A picture or PDF clip handed to Share from the detail: the original is opened only when a share is chosen,
/// re-checking History Lock, Collection Lock, Hide Clip Contents, and concealment invariants live at export time.
struct DeferredPictureTransfer: Transferable {
    struct Missing: Error {}

    let itemID: UUID
    let container: ModelContainer
    var isGIF = false
    var isPDF = false
    var resolvePolicy: @MainActor @Sendable () -> SealedClipLoader.Policy?

    @MainActor
    static func make(for item: ClipboardItem, container: ModelContainer, appState: MobileAppState) -> Self {
        let itemID = item.id
        return Self(
            itemID: itemID,
            container: container,
            isGIF: item.mimeType?.contains("gif") == true,
            isPDF: item.mimeType == UTType.pdf.identifier,
            resolvePolicy: { [weak appState] in
                guard let appState,
                      !appState.isHistoryLockedNow(),
                      !appState.secretReveal.isCoveredForPrivacy(itemID) else
                {
                    return nil
                }
                let selection = NSFWMode.Selection(
                    displayModeRaw: AppDefaults.store.value(for: Setting.nsfwMode),
                    strict: AppDefaults.store.value(for: Setting.skipSensitiveMedia)
                )
                return SealedClipLoader.Policy(
                    lockedCollectionIDs: LockedCollections.current(),
                    requiresNonSecret: true,
                    nsfwMode: selection.displayMode,
                    isNSFWRevealed: appState.secretReveal.isNSFWShown(itemID),
                    rejectsCredentials: true
                )
            }
        )
    }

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
        guard let policy = await MainActor.run(body: resolvePolicy),
              let loaded = await SealedClipLoader.load(itemID: itemID, container: container, policy: policy),
              !loaded.payload.isEmpty else { throw Missing() }
        return loaded.payload
    }
}
