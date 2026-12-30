// SPDX-License-Identifier: MIT
import PestoCore

/// A link card's page title and picture, fetched once when the card is first on screen, under the Link Previews switch
/// (ADR 0005) and never while the history is locked.
extension MobileAppState {
    func loadLinkPreview(for item: ClipboardItem, hasStoredImage: Bool = false) async -> Bool {
        guard !showsWelcome,
              let container = historyContainer,
              NSFWMode.Selection.current().allowsLinkPreview(
                  url: item.displayPreviewText, isFlagged: item.isNSFW
              ) else { return false }
        let editor = clipEditor(context: container.mainContext)
        return await linkPreviewLoader.load(item, hasStoredImage: hasStoredImage, isHistoryLocked: { [weak self] in
            (self?.isHistoryLockedNow() ?? true) || (self?.showsWelcome ?? true)
        }, editor: editor)
    }
}
