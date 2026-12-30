// SPDX-License-Identifier: MIT
import PestoCore
import SwiftData
import SwiftUI

/// What a card's menu and the selection bar do to a selection: the same functions, so a menu on one of several
/// selected cards and the bar agree. Each is one Undo step (ADR 0008).
extension GridView {
    /// Every selected clip, also those a search or a filter hides now; the bar and the delete question say how many.
    var orderedSelection: [UUID] {
        selection.ordered(shown: cachedFilteredIDs) { hidden in
            clips(hidden).sorted { $0.timestamp > $1.timestamp }.map(\.id)
        }
    }

    func clips(_ ids: [UUID]) -> [ClipboardItem] {
        guard let store = appState.historyStore else { return [] }
        return ids.compactMap(store.item(for:))
    }

    /// Read from the store and not from `@AppStorage`: a menu's closures would see the value of an earlier update.
    private var isCoveredNow: Bool {
        appState.isContentCovered(screenSharingPrivacy: AppDefaults.store.value(for: Setting.screenSharingPrivacy))
    }

    private var contentFilterNow: NSFWMode {
        NSFWMode.Selection(
            displayModeRaw: AppDefaults.store.value(for: Setting.nsfwMode),
            strict: AppDefaults.store.value(for: Setting.skipSensitiveMedia)
        ).displayMode
    }

    func targets(ofCard id: UUID) -> [UUID] {
        ShelfBulk.targets(selection: orderedSelection, requestedFor: id)
    }

    // MARK: Move

    /// Moves clips into a collection, or out of all of them with nil. A smart collection takes none.
    func moveClips(_ ids: [UUID], to collectionID: UUID?) {
        guard !appState.isHistoryLockedNow() else { return }
        if let collectionID, pinboards.first(where: { $0.id == collectionID })
            .map(CollectionTargets.accepts) != true { return }
        let items = clips(ids).filter { $0.collectionID != collectionID }
        guard !items.isEmpty else { return }
        let assignedOrders: [UUID: Int] = {
            guard let collectionID else { return [:] }
            let movingIDs = Set(items.map(\.id))
            let newOrders = CollectionOrder.ordersForNewlyAdded(
                count: items.count, into: collectionID, in: modelContext, excluding: movingIDs
            )
            var map: [UUID: Int] = [:]
            for (clip, order) in zip(items, newOrders) {
                if let order { map[clip.id] = order }
            }
            return map
        }()
        clipEditor.edit(items) { clip in
            clip.collectionID = collectionID
            clip.collectionOrder = assignedOrders[clip.id]
        }
    }

    func moveClips(ofCard id: UUID, to collectionID: UUID?) {
        moveClips(targets(ofCard: id), to: collectionID)
    }

    /// New Collection…: the inline creator in the chip bar opens, and its Add files these clips in the new collection.
    func beginNewCollection(_ ids: [UUID]) {
        guard !appState.isHistoryLockedNow(), !ids.isEmpty else { return }
        appState.pendingNewCollectionClipIDs = ids
        withAnimation(Motion.animation()) { appState.isCreatingCollection = true }
    }

    func beginNewCollection(withCard id: UUID) {
        beginNewCollection(targets(ofCard: id))
    }

    // MARK: Pin

    func willPin(_ ids: [UUID]) -> Bool {
        ShelfBulk.shouldPin(isPinned: clips(ids).map(\.isPinned))
    }

    func willPin(forCard id: UUID) -> Bool {
        willPin(targets(ofCard: id))
    }

    func togglePin(_ ids: [UUID]) {
        guard !appState.isHistoryLockedNow(), !ids.isEmpty else { return }
        let pinned = willPin(ids)
        let before = appState.shownContentHashes(of: ids)
        Task {
            await appState.attempt("Couldn\u{2019}t pin the clips") {
                try await appState.unlockedStorage?.setPinned(ids: ids, pinned: pinned)
            }
            if !before.isEmpty { await appState.redrawWhenTextArrives(changedFrom: before) }
        }
    }

    func togglePin(ofCard id: UUID) {
        togglePin(targets(ofCard: id))
    }

    // MARK: Sensitive

    func sensitivityPlan(_ ids: [UUID]) -> ShelfBulk.SensitivityPlan {
        let coveredByCover = isCoveredNow
        let filter = contentFilterNow
        return ShelfBulk.sensitivityPlan(
            clips(ids).map {
                ShelfBulk.SensitivityCandidate(
                    id: $0.id, type: $0.type, isNSFW: $0.isCoveredByContentFilter(in: filter),
                    isHiddenSecret: $0.sensitivityRaw != nil,
                    isCovered: coveredByCover && !revealedIDs.contains($0.id), isConcealed: false
                )
            },
            platform: .mac
        )
    }

    func sensitivityPlan(forCard id: UUID) -> ShelfBulk.SensitivityPlan {
        sensitivityPlan(targets(ofCard: id))
    }

    func treatAsSecretTargets(_ ids: [UUID]) -> [UUID] {
        ShelfBulk.treatAsSecretTargets(clips(ids).map {
            ShelfBulk.SecretCandidate(
                id: $0.id, type: $0.type, sensitivityRaw: $0.sensitivityRaw, analysisPending: $0.analysisPending
            )
        })
    }

    /// Treat as Secret from a card's Privacy menu or the selection bar: the selection when the card is part of one.
    func treatAsSecret(_ ids: [UUID]) {
        guard !appState.isHistoryLockedNow() else { return }
        appState.treatAsSecret(ids: treatAsSecretTargets(ids))
    }

    // MARK: Show / Hide

    /// Only clips on the shelf: Show never opens one the person cannot see.
    private func revealCandidates(_ ids: [UUID]) -> [ShelfBulk.RevealCandidate] {
        let shown = Set(cachedFilteredIDs)
        let coveredByCover = isCoveredNow
        let filter = contentFilterNow
        let canAuthenticate = appState.authenticationAvailability == .available
        return clips(ids.filter(shown.contains)).map {
            let isShownOutside = revealedIDs.contains($0.id)
            return ShelfBulk.RevealCandidate(
                id: $0.id,
                isSecret: $0.sensitivityRaw != nil,
                isSensitive: $0.isCoveredByContentFilter(in: filter),
                isCoveredByPrivacy: coveredByCover,
                isCoverShown: isShownOutside,
                isSecretShown: appState.revealedSecretIDs.contains($0.id),
                isSensitiveShown: isShownOutside,
                canAuthenticate: canAuthenticate,
                isPending: $0.analysisPending
            )
        }
    }

    func revealPlan(_ ids: [UUID]) -> ShelfBulk.RevealPlan {
        ShelfBulk.revealPlan(revealCandidates(ids))
    }

    private func revealSensitive(_ ids: [UUID]) {
        guard !ids.isEmpty else { return }
        appState.revealedCoverIDs.formUnion(ids)
        Task {
            for id in ids {
                await appState.storageService?.upgradePendingGIFIfNeeded(id: id)
            }
        }
    }

    func toggleReveal(_ ids: [UUID]) {
        carryOut(revealPlan(ids))
    }

    /// Show or Hide pressed on one card of a selection: every clip follows that card.
    func setRevealed(_ shows: Bool, on ids: [UUID]) {
        let candidates = revealCandidates(ids)
        let plan = shows ? ShelfBulk.revealPlan(candidates) : ShelfBulk.hidePlan(candidates)
        if plan.willShow == shows { carryOut(plan) }
    }

    private func carryOut(_ plan: ShelfBulk.RevealPlan) {
        guard !appState.isHistoryLockedNow(), !plan.isEmpty else { return }
        if !plan.willShow {
            appState.revealedSecretIDs.subtract(plan.secretTargets)
            appState.revealedCoverIDs.subtract(plan.sensitiveTargets)
            appState.revealedCoverIDs.subtract(plan.coverTargets)
            Announcer.announce(String(localized: "Hidden"))
            return
        }
        guard plan.needsAuthentication else {
            appState.revealedCoverIDs.formUnion(plan.coverTargets)
            revealSensitive(plan.sensitiveTargets)
            Announcer.announce(
                !plan.coverTargets.isEmpty && plan.sensitiveTargets.isEmpty
                    ? String(localized: "Privacy cover lifted")
                    : String(localized: "Shown")
            )
            return
        }
        let generation = hideSecretsGeneration
        Task {
            let reason = String(localized: "Show hidden clips on the shelf")
            guard await appState.authenticateInShelf(reason: reason) else { return }
            guard !appState.isHistoryLockedNow(), isHostVisible, hideSecretsGeneration == generation else { return }
            let visible = Set(cachedFilteredIDs)
            let allowedSecrets = plan.secretTargets.filter { visible.contains($0) }
            let allowedSensitive = plan.sensitiveTargets.filter { visible.contains($0) }
            if isPrivacyBlurred {
                let allTargets = allowedSecrets + allowedSensitive
                guard allTargets.allSatisfy({ appState.revealedCoverIDs.contains($0) }) else { return }
            }
            guard !allowedSecrets.isEmpty || !allowedSensitive.isEmpty else { return }
            appState.revealedSecretIDs.formUnion(allowedSecrets)
            revealSensitive(allowedSensitive)
            Announcer.announce(String(localized: "Shown"))
        }
    }

    /// Mark as Sensitive or Not Sensitive on clips; the ones that cannot be marked are left alone, and the person is
    /// told how many (a hidden secret changes with Show and Not a Secret, where Touch ID is asked).
    func markSensitive(_ ids: [UUID]) {
        guard !appState.isHistoryLockedNow() else { return }
        let plan = sensitivityPlan(ids)
        guard !plan.targets.isEmpty else { return }
        clipEditor.setSensitive(clips(plan.targets), to: plan.makeSensitive)
        if plan.skipped > 0 {
            appState.showUserMessage(
                String(
                    localized: "\(CountText.clips(plan.skipped)) left out. Hidden clips change one at a time."
                )
            )
        }
    }

    func toggleSensitive(ofCard id: UUID) {
        markSensitive(targets(ofCard: id))
    }

    // MARK: Mark

    func setMark(_ chosen: ClipMark?, on ids: [UUID]) {
        let items = clips(ids)
        guard !items.isEmpty, !appState.isHistoryLockedNow() else { return }
        let mark = chosen.flatMap { ClipMark.choosing($0, over: items.map(\.mark)) }
        clipEditor.edit(items) { $0.mark = mark }
    }

    // MARK: Delete

    func deletionNames(_ ids: [UUID]) -> ShelfDeletion.Named {
        let filter = contentFilterNow
        let coveredByCover = isCoveredNow
        return ShelfDeletion.named(ids, shown: Set(cachedFilteredIDs)) { id in
            guard let item = appState.historyStore?.item(for: id) else { return nil }
            let covered = coveredByCover || item.isCoveredByContentFilter(in: filter)
            return ShelfDeletion.name(
                of: item,
                isCovered: covered && !revealedIDs.contains(id) || appState.isWithheldByCollectionLock(item)
            )
        }
    }
}
