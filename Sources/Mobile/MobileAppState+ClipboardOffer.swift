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
        guard !showsWelcome, historyContainer != nil, !isHistoryLockedNow() else {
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
        if hasContent, MobileClipboard.isOwnWrite(on: pasteboard) {
            if count != lastSeen { defaults.set(count, for: Setting.lastSeenPasteboardChange) }
            markPasteboardConsumed(count, defaults: defaults)
            return
        }
        let persistedConsumed = defaults.value(for: Setting.lastConsumedPasteboardChange)
        if consumedPasteboardChange == count || (count > 0 && persistedConsumed == count) {
            consumedPasteboardChange = count
            hasSupportedPasteboardContent = false
            clipboardOfferCount = nil
            return
        }
        hasSupportedPasteboardContent = hasContent && !isConcealed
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
        guard !ItemProviderCapture.isConcealed(providers, pasteboardTypes: types) else {
            markPasteboardConsumed(count, defaults: defaults)
            return
        }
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
        guard !isHistoryLockedNow() else {
            hasSupportedPasteboardContent = false
            return
        }
        guard let capture else {
            markPasteboardConsumed(count, defaults: defaults)
            return
        }
        _ = await add(
            capture.with(captureMethod: .paste).with(isRemote: isRemote),
            into: resolvedDefaultPasteCollectionID(defaults: defaults),
            assignCollectionOnlyIfUnfiled: true,
            reportEmpty: false,
            bumpsExistingDuplicate: !isRemote
        )
        markPasteboardConsumed(count, defaults: defaults)
        recordAutomaticCapture(.working(clock()), defaults: defaults)
    }

    private func recordAutomaticCapture(_ status: AutomaticCaptureStatus, defaults: UserDefaults) {
        automaticCaptureStatus = status
        status.save(to: defaults)
    }

    func takeClipboardOffer(
        _ providers: [NSItemProvider],
        pasteboard: UIPasteboard = AppPasteboard.general,
        defaults: UserDefaults = AppDefaults.store
    ) async {
        guard !isHistoryLockedNow() else { return }
        clipboardOfferCount = nil
        let count = pasteboard.changeCount
        let types = pasteboard.types(forItemSet: nil)?.flatMap(\.self) ?? pasteboard.types
        let added = await add(
            from: providers,
            method: .paste,
            pasteboardTypes: types,
            into: resolvedDefaultPasteCollectionID(defaults: defaults),
            assignCollectionOnlyIfUnfiled: true
        )
        guard !isHistoryLockedNow() else { return }
        markPasteboardConsumed(count, defaults: defaults)
        defaults.set(count, for: Setting.lastSeenPasteboardChange)
        if added, case .blocked = automaticCaptureStatus {
            recordAutomaticCapture(.notTried, defaults: defaults)
        }
    }

    /// Handles the library toolbar's `PasteButton`: hides the button after consuming the current clipboard change
    /// (whether added, bumped as a duplicate, or empty), and clears any stale `.blocked` status once a paste succeeds.
    func pasteFromToolbar(
        _ providers: [NSItemProvider],
        into destination: UUID?,
        assignCollectionOnlyIfUnfiled: Bool,
        pasteboard: UIPasteboard = AppPasteboard.general,
        defaults: UserDefaults = AppDefaults.store
    ) async {
        guard !isHistoryLockedNow() else { return }
        let count = pasteboard.changeCount
        let types = pasteboard.types(forItemSet: nil)?.flatMap(\.self) ?? pasteboard.types
        let added = await add(
            from: providers,
            method: .paste,
            pasteboardTypes: types,
            into: destination,
            assignCollectionOnlyIfUnfiled: assignCollectionOnlyIfUnfiled
        )
        guard !isHistoryLockedNow() else { return }
        markPasteboardConsumed(count, defaults: defaults)
        defaults.set(count, for: Setting.lastSeenPasteboardChange)
        if added, case .blocked = automaticCaptureStatus {
            recordAutomaticCapture(.notTried, defaults: defaults)
        }
    }

    func dismissClipboardOffer() {
        clipboardOfferCount = nil
    }

    func noteOwnClipboardWrite(
        pasteboard: UIPasteboard = AppPasteboard.general,
        defaults: UserDefaults = AppDefaults.store
    ) {
        markPasteboardConsumed(pasteboard.changeCount, defaults: defaults)
    }

    private func markPasteboardConsumed(_ count: Int, defaults: UserDefaults) {
        consumedPasteboardChange = count
        if count > 0 {
            defaults.set(count, for: Setting.lastConsumedPasteboardChange)
        }
        hasSupportedPasteboardContent = false
        clipboardOfferCount = nil
    }
}
