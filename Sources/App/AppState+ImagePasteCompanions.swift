// SPDX-License-Identifier: MIT
import AppKit
import PestoCore

extension AppState {
    /// Enriches a just-written image clip on the pasteboard with companion flavours (TIFF for PNG, PNG for other
    /// image types) decoded inside the sandboxed `PestoImageDecoder.xpc` helper (ADR 0019). Leaves the pasteboard
    /// untouched if the helper fails, the history locks, or another copy landed in the meantime.
    func attachSanitizedImageCompanionsIfNeeded(for item: ClipboardItem) async {
        guard item.type == .image,
              !(MediaDecoding.current is InProcessMediaDecodeBackend),
              !isHistoryLockedNow(),
              !isWithheldByCollectionLock(item),
              let blob = item.blob,
              PasteFlavors.needsCompanionImageFlavor(forStoredType: blob.mimeType),
              let data = blob.decryptedData() else { return }

        let expectedChangeCount = AppPasteboard.withBoardLock { AppPasteboard.general.changeCount }
        let mimeType = blob.mimeType
        let isProtected = item.sensitivityRaw != nil
        let companions = await PasteFlavors.companionImageFlavorsAsync(forStoredType: mimeType, data: data)

        guard !companions.isEmpty,
              !Task.isCancelled,
              !isHistoryLockedNow(),
              AppPasteboard.withBoardLock({ AppPasteboard.general.changeCount }) == expectedChangeCount else { return }

        writeToPasteboard { pb in
            Self.beginWrite(on: pb, protected: isProtected)
            _ = ClipPasteboardWriter.fill(
                pb, with: item, fileURLs: [], data: data, richPayload: nil, companionImages: companions
            )
        }
        if isProtected { scheduleSecretClear() }
    }
}
