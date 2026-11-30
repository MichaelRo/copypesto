// SPDX-License-Identifier: MIT
import Foundation
import PestoCore
import UIKit

/// The clipboard when Pesto comes to the front: something new is offered (the Paste button, no prompt) or, with "Add
/// copies when Pesto opens" on, added at once (iOS asks for permission). One change count is handled once, and what
/// Pesto itself wrote is never offered.
extension MobileAppState {
    func clipboardDidBecomeActive(
        pasteboard: UIPasteboard = AppPasteboard.general, defaults: UserDefaults = AppDefaults.store,
        permitsAutomaticCapture: Bool = true
    ) async {
        guard historyContainer != nil, !isHistoryLockedNow() else {
            hasSupportedPasteboardContent = false
            clipboardOfferCount = nil
            return
        }
        let count = pasteboard.changeCount
        let hasContent = pasteboard.hasStrings || pasteboard.hasURLs || pasteboard.hasImages
        let lastSeen = defaults.value(for: Setting.lastSeenPasteboardChange)
        hasSupportedPasteboardContent = hasContent
        if hasContent, MobileClipboard.isOwnWrite(on: pasteboard) {
            if count != lastSeen { defaults.set(count, for: Setting.lastSeenPasteboardChange) }
            clipboardOfferCount = nil
            return
        }
        if !hasContent || clipboardOfferCount != count {
            clipboardOfferCount = nil
        }
        let decision = ClipboardOffer.decide(
            changeCount: count,
            lastSeen: lastSeen,
            hasContent: hasContent,
            addsAutomatically: permitsAutomaticCapture && defaults.value(for: Setting.addsCopiesOnOpen)
        )
        switch decision {
        case .nothing:
            return
        case .offer:
            defaults.set(count, for: Setting.lastSeenPasteboardChange)
            clipboardOfferCount = count
        case .addNow:
            defaults.set(count, for: Setting.lastSeenPasteboardChange)
            clipboardOfferCount = nil
            let added = await add(
                from: pasteboard.itemProviders,
                method: .paste,
                pasteboardTypes: pasteboard.types,
                into: resolvedDefaultPasteCollectionID(defaults: defaults),
                assignCollectionOnlyIfUnfiled: true,
                reportEmpty: false
            )
            if added { lastAutomaticCapture = clock() }
        }
    }

    func takeClipboardOffer(_ providers: [NSItemProvider], defaults: UserDefaults = AppDefaults.store) async {
        clipboardOfferCount = nil
        await add(
            from: providers,
            method: .paste,
            into: resolvedDefaultPasteCollectionID(defaults: defaults),
            assignCollectionOnlyIfUnfiled: true
        )
    }

    func dismissClipboardOffer() {
        clipboardOfferCount = nil
    }
}
