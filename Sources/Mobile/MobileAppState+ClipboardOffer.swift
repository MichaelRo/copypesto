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
        let lastSeen = defaults.value(for: Setting.lastSeenPasteboardChange)
        // `types` names only the first item's types; a marker on any item makes the whole copy private.
        let types = pasteboard.types(forItemSet: nil)?.flatMap(\.self) ?? pasteboard.types
        let hasContent = ItemProviderCapture.choose(typeIdentifiers: pasteboard.types) != nil
        let isConcealed = types.contains(where: ExclusionRules.concealedTypeMarkers.contains)
        hasSupportedPasteboardContent = hasContent && !isConcealed
        if hasContent, MobileClipboard.isOwnWrite(on: pasteboard) {
            if count != lastSeen { defaults.set(count, for: Setting.lastSeenPasteboardChange) }
            clipboardOfferCount = nil
            return
        }
        if !hasContent || clipboardOfferCount != count {
            clipboardOfferCount = nil
        }
        let isRemote = KeyboardCapture.isFromAnotherDevice(types: types)
        let decision = ClipboardOffer.decide(
            changeCount: count,
            lastSeen: lastSeen,
            hasContent: hasContent,
            addsAutomatically: permitsAutomaticCapture && defaults.value(for: Setting.addsCopiesOnOpen),
            isFromAnotherDevice: isRemote,
            keepsRemoteCopies: defaults.value(for: Setting.keepsRemoteCopies),
            isConcealed: isConcealed
        )
        switch decision {
        case .nothing:
            return
        case .offer:
            defaults.set(count, for: Setting.lastSeenPasteboardChange)
            clipboardOfferCount = count
        case .addNow:
            await addClipboardOfferNow(
                pasteboard: pasteboard,
                count: count,
                defaults: defaults,
                types: types,
                isRemote: isRemote
            )
        }
    }

    private func addClipboardOfferNow(
        pasteboard: UIPasteboard, count: Int, defaults: UserDefaults, types: [String], isRemote: Bool
    ) async {
        defaults.set(count, for: Setting.lastSeenPasteboardChange)
        clipboardOfferCount = nil
        let providers = pasteboard.itemProviders
        guard !ItemProviderCapture.isConcealed(providers, pasteboardTypes: types) else { return }
        guard !providers.isEmpty else {
            recordAutomaticCapture(.blocked(clock()), defaults: defaults)
            return
        }
        let capture: PasteboardCapture?
        do {
            capture = try await ItemProviderCapture.capture(from: providers, pasteboardTypes: types)
        } catch {
            if AutomaticCaptureStatus.isPermissionDenial(error) {
                recordAutomaticCapture(.blocked(clock()), defaults: defaults)
            }
            return
        }
        guard let capture else { return }
        _ = await add(
            capture.with(captureMethod: .paste).with(isRemote: isRemote),
            into: resolvedDefaultPasteCollectionID(defaults: defaults),
            assignCollectionOnlyIfUnfiled: true,
            reportEmpty: false,
            bumpsExistingDuplicate: !isRemote
        )
        recordAutomaticCapture(.working(clock()), defaults: defaults)
    }

    private func recordAutomaticCapture(_ status: AutomaticCaptureStatus, defaults: UserDefaults) {
        automaticCaptureStatus = status
        status.save(to: defaults)
    }

    func takeClipboardOffer(_ providers: [NSItemProvider], defaults: UserDefaults = AppDefaults.store) async {
        clipboardOfferCount = nil
        let types = AppPasteboard.general.types(forItemSet: nil)?.flatMap(\.self) ?? AppPasteboard.general.types
        let added = await add(
            from: providers,
            method: .paste,
            pasteboardTypes: types,
            into: resolvedDefaultPasteCollectionID(defaults: defaults),
            assignCollectionOnlyIfUnfiled: true
        )
        if added, case .blocked = automaticCaptureStatus {
            recordAutomaticCapture(.notTried, defaults: defaults)
        }
    }

    /// Handles the library toolbar's `PasteButton`: hides the button when the clipboard holds nothing keepable, and
    /// clears any stale `.blocked` status once a paste succeeds.
    func pasteFromToolbar(
        _ providers: [NSItemProvider],
        into destination: UUID?,
        assignCollectionOnlyIfUnfiled: Bool,
        pasteboard: UIPasteboard = AppPasteboard.general,
        defaults: UserDefaults = AppDefaults.store
    ) async {
        let types = pasteboard.types(forItemSet: nil)?.flatMap(\.self) ?? pasteboard.types
        let added = await add(
            from: providers,
            method: .paste,
            pasteboardTypes: types,
            into: destination,
            assignCollectionOnlyIfUnfiled: assignCollectionOnlyIfUnfiled
        )
        if added {
            if case .blocked = automaticCaptureStatus {
                recordAutomaticCapture(.notTried, defaults: defaults)
            }
        } else {
            hasSupportedPasteboardContent = false
            clipboardOfferCount = nil
            defaults.set(pasteboard.changeCount, for: Setting.lastSeenPasteboardChange)
        }
    }

    func dismissClipboardOffer() {
        clipboardOfferCount = nil
    }
}
