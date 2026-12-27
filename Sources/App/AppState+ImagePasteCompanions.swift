// SPDX-License-Identifier: MIT
import AppKit
import PestoCore

extension AppState {
    /// Enriches a just-written image clip on the pasteboard with companion flavours (TIFF for PNG, PNG for other
    /// image types) decoded inside the sandboxed `PestoImageDecoder.xpc` helper (ADR 0019). Leaves the pasteboard
    /// untouched if the helper fails, the history locks, or another copy landed in the meantime.
    func attachSanitizedImageCompanionsIfNeeded(for item: ClipboardItem) async {
        guard item.type == .image,
              !MediaDecoding.current.decodesInProcess,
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
              !isHistoryLockedNow() else { return }

        let wrote: Bool = writeToPasteboard { pb in
            guard pb.changeCount == expectedChangeCount else { return false }
            pb.addTypes(companions.map(\.type), owner: nil)
            for flavor in companions {
                pb.setData(flavor.data, forType: flavor.type)
            }
            return true
        }
        if wrote, isProtected { scheduleSecretClear() }
    }
}
