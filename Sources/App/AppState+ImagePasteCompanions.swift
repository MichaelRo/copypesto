// SPDX-License-Identifier: MIT
import AppKit
import PestoCore

extension AppState {
    /// Single-use decrypted bytes handed from `writeItem` to `attachSanitizedImageCompanionsIfNeeded` so pasting an
    /// image does not decrypt the same multi-MB blob twice. Cleared immediately on consumption, lock, or next write.
    struct PendingImageCompanion {
        let itemID: UUID
        let mimeType: String
        let data: Data
    }

    /// Enriches a just-written image clip on the pasteboard with companion flavours (TIFF for PNG, PNG for other
    /// image types) decoded inside the sandboxed `PestoImageDecoder.xpc` helper (ADR 0019). Leaves the pasteboard
    /// untouched if the helper fails, the history locks, or another copy landed in the meantime.
    func attachSanitizedImageCompanionsIfNeeded(for item: ClipboardItem) async {
        let handed = pendingImageCompanion.flatMap { $0.itemID == item.id ? $0 : nil }
        pendingImageCompanion = nil
        guard item.type == .image,
              !MediaDecoding.current.decodesInProcess,
              !isHistoryLockedNow(),
              !isWithheldByCollectionLock(item),
              let mimeType = handed?.mimeType ?? item.blob?.mimeType,
              PasteFlavors.needsCompanionImageFlavor(forStoredType: mimeType),
              let data = handed?.data ?? item.blob?.decryptedData() else { return }

        await attachSanitizedImageCompanions(mimeType: mimeType, data: data, isProtected: item.sensitivityRaw != nil)
    }

    /// Consumes the single-use `pendingImageCompanion` staged by `writeItem` for `itemID` without capturing a
    /// non-Sendable `ClipboardItem` across a `@Sendable` paste-preparation closure.
    func attachStagedImageCompanionsIfNeeded(for itemID: UUID, isProtected: Bool) async {
        let handed = pendingImageCompanion.flatMap { $0.itemID == itemID ? $0 : nil }
        pendingImageCompanion = nil
        guard let handed,
              !MediaDecoding.current.decodesInProcess,
              !isHistoryLockedNow(),
              PasteFlavors.needsCompanionImageFlavor(forStoredType: handed.mimeType) else { return }

        await attachSanitizedImageCompanions(mimeType: handed.mimeType, data: handed.data, isProtected: isProtected)
    }

    private func attachSanitizedImageCompanions(mimeType: String, data: Data, isProtected: Bool) async {
        let expectedChangeCount = AppPasteboard.withBoardLock { AppPasteboard.general.changeCount }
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
