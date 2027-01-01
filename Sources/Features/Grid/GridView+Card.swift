// SPDX-License-Identifier: MIT
import os
import PestoCore
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

extension GridView {
    var shelfMenuOverlay: some View {
        ShelfMenuOverlayView(
            anchor: focusAnchor,
            dragCoordinator: dragCoordinator,
            scrollTrigger: scrollTrigger,
            cardSize: cardDimensions,
            isRTL: layoutDirection == .rightToLeft,
            itemCount: { displayedItems.count },
            itemIDAt: { displayedItems.indices.contains($0) ? displayedItems[$0].id : nil },
            indexOfItem: { displayedIndexByID[$0] },
            buildBackgroundMenu: { buildBackgroundContextMenu() }
        )
    }

    func handleFocusIndexChange(_ idx: Int) {
        guard idx < displayedItems.count else { return }
        let item = displayedItems[idx]
        focusedID = item.id
        if !isPinnedHost {
            appState.focusedClipChanged(item.id)
        }
        let color = item.sourceDominantColorHex.flatMap { Color(hex: $0) } ?? .clear
        onFocusChanged?(color, CGFloat(idx) / max(1, CGFloat(displayedItems.count - 1)))
        quickLookController.reconcileWithPanel()
        if quickLookController.isOpen {
            if allowsQuickLook(for: item) {
                quickLookController.show(item: item, container: modelContext.container) {
                    allowsQuickLook(for: item)
                }
            } else {
                quickLookController.close()
            }
        }
    }

    func setHostScrolling(_ scrolling: Bool) {
        if scrollState.isScrolling != scrolling { scrollState.isScrolling = scrolling }
        let host = hostKind
        let seq = scrollState.nextScrollSequence()
        AnimatedGIFClock.shared.setScrolling(scrolling, for: host)
        Task { await MacScrollDecodeLimiter.shared.setScrolling(scrolling, for: host, seq: seq) }
    }

    /// To the edge, not to the first clip's id: a clip copied while the shelf was closed arrives in the same update
    /// that opens it, and the id of the clip that *was* first left the new one off screen.
    func scrollToStart() {
        setHostScrolling(false)
        scrollTrigger.scrollToStart(firstItemID: displayedItems.first?.id)
    }

    /// Trims paged-in cards and encoded thumbnail caches 3 s after the shelf hides while keeping the first page warm
    /// for < 100 ms reopen (P0-6). Only purges shared caches when neither host window is visible.
    func scheduleIdleTrim() {
        idleTrimTask?.cancel()
        idleTrimTask = Task {
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled, !isHostVisible else { return }
            let bothHidden = !appState.isOverlayVisible && !appState.isPinnedWindowVisible
            if displayLimit > Self.initialDisplayLimit {
                if bothHidden {
                    for clip in displayedItems.dropFirst(Self.initialDisplayLimit) {
                        ThumbnailCache.shared.remove(for: clip.id)
                    }
                }
                setDisplayLimit(Self.initialDisplayLimit)
            }
            if bothHidden {
                ThumbnailService.trimEncodedPreviews()
            }
        }
    }

    func cancelIdleTrim() {
        idleTrimTask?.cancel()
        idleTrimTask = nil
    }

    private static let hoverLogger = Logger(subsystem: AppIdentity.logSubsystem, category: "HoverCard")

    private func loadHoverClip(
        id: UUID, secretShown: Bool, showsNSFW: Bool, needsMedia: Bool
    ) async
    -> HoverClip? {
        guard let storage = appState.unlockedStorage else { return nil }
        do {
            return try await storage.hoverClip(
                id: id, collectionLock: appState.collectionLock, scope: appState.selectedCollectionID,
                secretShown: secretShown, showsNSFW: showsNSFW, needsMedia: needsMedia
            )
        } catch {
            Self.hoverLogger.error("Reading hover details failed: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    private func hoverAllowedUnderCover(id: UUID) -> Bool {
        !appState.isContentCovered(screenSharingPrivacy: AppDefaults.store.value(for: Setting.screenSharingPrivacy))
            || revealedIDs.contains(id)
    }

    private func copyHoverRecognizedText(id: UUID) async -> Bool {
        guard let storage = appState.unlockedStorage else { return false }
        do {
            let text = try await storage.hoverRecognizedText(
                id: id, collectionLock: appState.collectionLock, scope: appState.selectedCollectionID
            )
            guard !Task.isCancelled, HoverCardHost.shared.isPresenting(id),
                  !appState.isHistoryLockedNow(), hoverAllowedUnderCover(id: id) else
            {
                return false
            }
            guard let text else {
                appState.showUserMessage("Couldn’t read the text in this picture.")
                return false
            }
            appState.writeRecognizedText(text)
            Announcer.announce("Copied")
            return true
        } catch {
            Self.hoverLogger.error("Reading recognized text failed: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    struct CardRowContext: Equatable {
        let collections: [CollectionRef]
        let showsFirstCopyTime: Bool
        let isBlurred: Bool
        let detailSuppressed: Bool
        let cardSettings: CardSettings
        let acceptsReorderDrop: Bool
    }

    var cardRail: some View {
        let mediaRevision = isHostVisible ? (appState.historyStore?.mediaRevision ?? 0) : 0
        let storeRevision = isHostVisible ? (appState.historyStore?.revision ?? 0) : 0
        let isFilterPending = isHostVisible && !appState.isHistoryLocked && filterKey != appliedFilterKey
        let actions = cardActions
        let editor = clipEditor
        let rowContext = CardRowContext(
            collections: cachedCollections,
            showsFirstCopyTime: cachedIsStaticCollectionSelected,
            isBlurred: isPrivacyBlurred,
            detailSuppressed: detailSuppressed,
            cardSettings: CardSettings(
                cardSizeRaw: cardSizeRaw,
                cardWidth: cardWidth,
                nsfwModeRaw: nsfwModeRaw,
                linkPreviews: linkPreviews
            ),
            acceptsReorderDrop: cachedIsStaticCollectionSelected && appState.draggingItemID != nil
        )
        let syncValues = makeSharedSyncValues(actions: actions, editor: editor, rowContext: rowContext)
        let shared = ensureSharedContext(actions: actions, editor: editor, rowContext: rowContext, values: syncValues)
        let isEmptyOrLocked = appState.isHistoryLocked || emptyState != nil
        let railItems = isEmptyOrLocked ? [] : displayedItems
        let suggestedID: UUID? = if !isEmptyOrLocked, !rowContext.isBlurred {
            appState.shelfSuggestion?.targetClipID
        } else {
            nil
        }
        let visualRevision = syncValues.visualRevision(
            mediaRevision: mediaRevision,
            filterEditGeneration: filterEditGeneration,
            storeRevision: storeRevision,
            selectedCollectionID: appState.selectedCollectionID
        )
        let totalLibraryCount = appState.historyStore?.items.count ?? cachedFilteredItems.count
        return ShelfRailHostView(
            trigger: scrollTrigger,
            usesPooledRail: totalLibraryCount > ShelfRailCollectionView.fullPrepareLimit,
            items: railItems,
            totalCount: cachedFilteredItems.count,
            isHidden: appState.isHistoryLocked,
            isHostVisible: isHostVisible,
            isHistoryLocked: appState.isHistoryLocked,
            isPrivacyBlurred: rowContext.isBlurred,
            cardSize: cardDimensions,
            isRTL: layoutDirection == .rightToLeft,
            selection: selection,
            flashedID: flashedID,
            suggestedID: suggestedID,
            revealedCoverIDs: revealedIDs,
            revealedSecretIDs: appState.revealedSecretIDs,
            shouldAnimateDiff: shouldAnimateNextRailDiff,
            visualRevision: visualRevision,
            listingVersion: displayedItemsVersion,
            isFilterPending: isFilterPending,
            syncValues: syncValues,
            shared: shared,
            modelContainer: modelContext.container,
            onLiveScrollChanged: handleLiveScrollChanged,
            onDiscreteScroll: handleDiscreteScroll,
            onPointerMoved: handleRailPointerMoved,
            onNeedsMoreItems: loadNextRailPage,
            buildBackgroundMenu: buildBackgroundContextMenu
        )
    }

    private func makeSharedSyncValues(
        actions: CardActions,
        editor: ClipEditor,
        rowContext: CardRowContext
    )
    -> ShelfCardSharedContext.SyncValues {
        ShelfCardSharedContext.SyncValues(
            appState: appState,
            shelfActions: shelfActions,
            modelContext: modelContext,
            cardActions: actions,
            clipEditor: editor,
            showRequest: showRequest,
            hideSecretsGeneration: hideSecretsGeneration,
            unavailableHotkeySlots: appState.hotkeyController.unavailableSlots,
            previewsAllowed: !appState.isHistoryLocked,
            canRevealHidden: appState.authenticationAvailability == .available,
            inCollection: appState.selectedCollectionID != nil,
            cardDimensions: cardDimensions,
            isLight: detail.isLight,
            rowContext: rowContext,
            displayedCount: displayedItems.count,
            layoutDirection: layoutDirection,
            differentiateWithoutColorOverride: differentiateWithoutColorOverride,
            reduceTransparencyOverride: reduceTransparencyOverride,
            copyOnly: copyOnly,
            pasteImmediately: pasteImmediately,
            onReorderItem: { sourceID, targetID, side in
                reorderItem(from: sourceID, relativeTo: targetID, side: side)
            },
            onReorderAccessibilityMove: { itemID, delta in
                reorderAccessibilityMove(itemID: itemID, delta: delta)
            }
        )
    }

    private func ensureSharedContext(
        actions: CardActions,
        editor: ClipEditor,
        rowContext: CardRowContext,
        values: ShelfCardSharedContext.SyncValues
    )
    -> ShelfCardSharedContext {
        if let existing = railContextHolder.context { return existing }
        let created = ShelfCardSharedContext(
            appState: appState,
            shelfActions: shelfActions,
            modelContext: modelContext,
            focusState: focusState,
            focusAnchor: focusAnchor,
            scrollState: scrollState,
            cardInsertion: cardInsertion,
            dragCoordinator: dragCoordinator,
            cardActions: actions,
            clipEditor: editor,
            rowContext: rowContext,
            onReorderItem: values.onReorderItem,
            onReorderAccessibilityMove: values.onReorderAccessibilityMove
        )
        railContextHolder.context = created
        return created
    }

    private func handleLiveScrollChanged(_ scrolling: Bool) {
        setHostScrolling(scrolling)
        if scrolling {
            if keyboardRevealedID != nil { keyboardRevealedID = nil }
            if pointerOrigin != nil { pointerOrigin = nil }
            if scrollState.pointerHasMoved { scrollState.pointerHasMoved = false }
        } else {
            pointerOrigin = NSEvent.mouseLocation
        }
    }

    private func handleDiscreteScroll() {
        ActivityGate.shared.noteActivity()
        if keyboardRevealedID != nil { keyboardRevealedID = nil }
        pointerOrigin = NSEvent.mouseLocation
        if scrollState.pointerHasMoved { scrollState.pointerHasMoved = false }
    }

    private func handleRailPointerMoved(_ point: NSPoint) {
        guard !scrollState.pointerHasMoved else { return }
        guard let origin = pointerOrigin else {
            pointerOrigin = point
            return
        }
        if DetailPopoverPolicy.pointerMoved(from: origin, to: point) {
            scrollState.pointerHasMoved = true
        }
    }

    private func loadNextRailPage() {
        let nextLimit = ShelfPagination.nextLimit(after: displayLimit, total: cachedFilteredItems.count)
        guard nextLimit > displayLimit else { return }
        shouldAnimateNextRailDiff = false
        setDisplayLimit(nextLimit)
    }

    private func reorderAccessibilityMove(itemID: UUID, delta: Int) {
        guard let current = displayedItems.firstIndex(where: { $0.id == itemID }) else { return }
        let targetIndex = current + delta
        guard displayedItems.indices.contains(targetIndex) else { return }
        let side: CollectionReorder.Side = delta < 0 ? .before : .after
        reorderItem(from: itemID, relativeTo: displayedItems[targetIndex].id, side: side)
        Announcer.announce(delta < 0 ? String(localized: "Moved earlier") : String(localized: "Moved later"))
    }

    /// What every card on this shelf can do. Built once per update of the grid, not once per card.
    var cardActions: CardActions {
        let editor = clipEditor
        var actions = CardActions(
            loadHoverClip: { id, secretShown, showsNSFW, needsMedia in
                await loadHoverClip(id: id, secretShown: secretShown, showsNSFW: showsNSFW, needsMedia: needsMedia)
            },
            allowsHoverClip: { id, collectionID in
                !appState.isHistoryLockedNow() && hoverAllowedUnderCover(id: id) &&
                    appState.collectionLock.admits(collectionID: collectionID, in: appState.selectedCollectionID)
            },
            copyHoverText: { id in await copyHoverRecognizedText(id: id) },
            detailDismissed: { keyboardRevealedID = nil },
            pointerEntered: { keyboardRevealedID = nil },
            click: { handleClick($1, item: $0) },
            paste: { selectItem($0) },
            aiAction: { runAIAction($1, on: $0) },
            toggleSensitive: { toggleSensitive(ofCard: $0.id) },
            alwaysCoverApp: { editor.alwaysCoverClips(fromAppOf: $0) },
            coverAppOffer: { item in
                appState.storageService?.learnedRules.coverAppOffer(
                    bundleID: item.sourceBundleID, appName: item.sourceAppName, isRemote: item.isRemote
                )
            },
            treatAsSecret: { treatAsSecret(targets(ofCard: $0.id)) },
            notASecret: { appState.showAsNotSecret($0.id, surface: isPinnedHost ? .pinnedWindow : .shelf) },
            setExpiry: { item, date in
                editor.edit(clips(targets(ofCard: item.id)), refreshesRow: false, changesFilter: false) {
                    $0.expiresAt = date
                }
            },
            quickLook: { item in
                guard canExportOrShare(item) else { return }
                keyboardRevealedID = nil
                quickLookController.toggle(
                    item: item,
                    container: modelContext.container,
                    allowsRevealedNSFW: revealedIDs.contains(item.id)
                ) {
                    !item.isDeleted && canExportOrShare(item)
                }
            },
            authenticate: { reason in await appState.authenticateInShelf(reason: reason) },
            decodeJWT: { item in
                guard await appState.authenticateInShelf(reason: "Decode a token that is hidden on the shelf") else {
                    return nil
                }
                guard !item.isDeleted,
                      !appState.isHistoryLockedNow(),
                      !isPrivacyBlurred || revealedIDs.contains(item.id),
                      item.sensitivity == .jwt,
                      let text = ClipText.full(of: item),
                      let decoding = JWTDecoder.decode(text) else { return nil }
                return .decoded(decoding)
            },
            decodePopoverKeys: { appState.decodePopoverKeys = $0 },
            copyProtectedText: { appState.writeText($0, protected: true) },
            pasteAs: { selectItemWithTransform($0, transform: $1) },
            pasteSplit: { pasteSplitOneByOne($0, by: $1) },
            copyTransformed: { copyItemWithTransform($0, transform: $1) },
            structuredTransforms: { item in
                let covered = appState.isContentCovered(
                    screenSharingPrivacy: AppDefaults.store.value(for: Setting.screenSharingPrivacy)
                ) && !revealedIDs.contains(item.id)
                guard !item.isDeleted,
                      !appState.isHistoryLockedNow(),
                      !appState.isWithheldByCollectionLock(item),
                      !covered else { return [] }
                return StructuredPaste.offered(for: item)
            },
            entityAction: { entity in
                EntityActionRunner.run(entity)
                appState.close()
            },
            buildDragSession: { leadItem, origin, renderPlatter in
                makeNativeDragSession(for: leadItem, origin: origin, renderPlatter: renderPlatter)
            },
            assignHotkey: { assignShortcut($1, toClip: $0.id) },
            togglePin: { togglePin(ofCard: $0.id) },
            editText: { appState.openTextEditor?($0, true) },
            copy: { item in
                let joins = Self.canJoin(clips(targets(ofCard: item.id)))
                if joins { copySelectedJoined() } else { copyToPasteboard(item) }
            },
            recognizedTextOffered: { !appState.isHistoryLockedNow() && RecognizedText.isOffered(for: $0) },
            copyRecognizedText: { copyRecognizedText($0) },
            copyText: { copyText($0, $1) },
            copySecretText: { copyText($0, $1, protected: true) },
            copyImageData: { copyImageData($1, from: $0) },
            copyImage: { copyImage($1, from: $0) },
            saveImage: { saveImage($0) },
            saveImageAs: { saveImageAs($0) },
            share: { shareItem($0, from: $1) },
            barcodesAllowed: { item in
                let covered = appState.isContentCovered(
                    screenSharingPrivacy: AppDefaults.store.value(for: Setting.screenSharingPrivacy)
                ) && !revealedIDs.contains(item.id)
                return !item.isDeleted && !appState.isHistoryLockedNow()
                    && !appState.isWithheldByCollectionLock(item) && !covered
                    && item.sensitivityRaw == nil && !item.isNSFW && !item.analysisPending
            },
            allowsLiveMenuContent: { item in
                let covered = appState.isContentCovered(
                    screenSharingPrivacy: AppDefaults.store.value(for: Setting.screenSharingPrivacy)
                ) && !revealedIDs.contains(item.id)
                return !item.isDeleted && !appState.isHistoryLockedNow()
                    && !appState.isWithheldByCollectionLock(item) && !covered
            },
            barcodeContainer: modelContext.container,
            imageBytesForBarcodes: { item in
                guard !appState.isHistoryLockedNow(),
                      !appState.isWithheldByCollectionLock(item),
                      item.sensitivityRaw == nil,
                      !item.isNSFW,
                      !item.analysisPending else { return nil }
                return item.blob?.decryptedData()
            },
            openURL: { url in LinkOpener.perform(.openInBrowser(url)) },
            moveToCollection: { moveClips(ofCard: $0.id, to: $1) },
            delete: { requestDelete(ofCard: $0.id) },
            revealChanged: { item, shown in
                if shown {
                    appState.revealedCoverIDs.insert(item.id)
                    let id = item.id
                    Task { await appState.storageService?.upgradePendingGIFIfNeeded(id: id) }
                } else {
                    appState.revealedCoverIDs.remove(item.id)
                }
            },
            secretRevealChanged: { item, shown in
                if shown {
                    appState.revealedSecretIDs.insert(item.id)
                } else {
                    appState.revealedSecretIDs.remove(item.id)
                }
            }
        )
        actions.copyAsFile = { copyAsFile($0) }
        actions.setMark = { setMark($1, forCard: $0.id) }
        actions.newCollection = { beginNewCollection(withCard: $0.id) }
        actions.willPin = { willPin(forCard: $0.id) }
        actions.sensitivityPlan = { sensitivityPlan(forCard: $0.id) }
        actions.bulkRevealPlan = { item in
            let ids = targets(ofCard: item.id)
            return ids.count > 1 ? revealPlan(ids) : nil
        }
        actions.bulkSetRevealed = { setRevealed($1, on: targets(ofCard: $0.id)) }
        actions.menuTargets = { clips(targets(ofCard: $0.id)) }
        actions.canTreatAsSecret = { !treatAsSecretTargets(targets(ofCard: $0.id)).isEmpty }
        actions.showDetails = { showDetails(of: $0) }
        if !copyOnly {
            actions.toggleSelection = { selection.toggle($0.id) }
            actions.offersSelect = { _ in isSearchActiveHere || !selection.isEmpty }
        }
        if copyOnly {
            actions.paste = nil
        } else {
            actions.pasteAsFile = { pasteAsFile($0) }
            actions.pasteAll = { pasteAllSelected() }
            actions.pasteOneByOne = { pasteSelectedOneByOne() }
        }
        return actions
    }

    /// Every edit to a clip goes through one editor, so none of them skips the rollback, the message or the row
    /// refresh.
    var clipEditor: ClipEditor {
        ClipEditor(
            context: modelContext,
            historyStore: appState.historyStore,
            report: { appState.attempt($0, $1) },
            didEdit: { filterEditGeneration += 1 },
            undoHistory: appState.undoHistory,
            learnedRules: appState.storageService?.learnedRules,
            isLocked: { appState.refusesHistoryChanges }
        )
    }

    func makeNativeDragSession(
        for leadItem: ClipboardItem,
        origin: NSPoint,
        renderPlatter: (Int) -> NSImage?
    )
    -> CardDragSession? {
        guard !appState.isHistoryLockedNow() else { return nil }
        let lockedCollections = LockedCollections.current()
        let isPrivacyCovered = isPrivacyBlurred
        let mode = nsfwMode
        let targetIDs = targets(ofCard: leadItem.id)
        let targetClips = clips(targetIDs)
        let candidates = targetClips.isEmpty ? [leadItem] : targetClips
        let entries: [CardDragPayloadBuilder.Entry] = candidates.compactMap { clip in
            guard !clip.isDeleted,
                  appState.collectionLock.admits(
                      collectionID: clip.collectionID,
                      in: appState.selectedCollectionID
                  ) else { return nil }
            let isShown = revealedIDs.contains(clip.id)
            let concealment = CardConcealment(
                item: clip,
                nsfwMode: mode,
                screenShare: isPrivacyCovered && !isShown,
                nsfwShown: isShown,
                secretShown: appState.revealedSecretIDs.contains(clip.id)
            )
            guard concealment.allowsDrag else { return nil }
            let isInLockedCollection = clip.collectionID.map { lockedCollections.contains($0) } ?? false
            let allowsExternal = concealment.allowsExternalDrag
                && !isInLockedCollection
                && clip.timedExpiry.map { $0 > .now } != false
            return CardDragPayloadBuilder.Entry(
                item: clip,
                allowsExternal: allowsExternal,
                offersFile: ClipboardCard.offersFileRepresentation(for: clip),
                resolvePolicy: dragPolicyResolver(for: clip.id)
            )
        }
        guard !entries.isEmpty else { return nil }
        return CardDragPayloadBuilder.makeSession(
            entries: entries,
            previewImage: renderPlatter(entries.count),
            originInView: origin,
            host: isPinnedHost ? .pinnedWindow : .shelf,
            appState: appState
        )
    }

    func dragPolicyResolver(for itemID: UUID) -> @MainActor @Sendable () -> SealedClipLoader.Policy? {
        { [weak appState] in
            guard let appState, !appState.isHistoryLockedNow(),
                  !appState.isContentCovered(
                      screenSharingPrivacy: AppDefaults.store.value(for: Setting.screenSharingPrivacy)
                  ) else { return nil }
            let selection = NSFWMode.Selection(
                displayModeRaw: AppDefaults.store.value(for: Setting.nsfwMode),
                strict: AppDefaults.store.value(for: Setting.skipSensitiveMedia)
            )
            return SealedClipLoader.Policy(
                lockedCollectionIDs: LockedCollections.current(),
                requiresNonSecret: !appState.revealedSecretIDs.contains(itemID),
                nsfwMode: selection.displayMode,
                isNSFWRevealed: appState.revealedCoverIDs.contains(itemID),
                rejectsCredentials: true
            )
        }
    }

    func reorderItem(from sourceID: UUID, relativeTo targetID: UUID, side: CollectionReorder.Side) {
        guard appState.historyStore != nil, cachedIsStaticCollectionSelected,
              let collectionID = appState.selectedCollectionID else { return }
        let descriptor = FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.collectionID == collectionID })
        let allInCollection = (try? modelContext.fetch(descriptor)) ?? cachedFilteredItems
        let updates = CollectionOrder.reorderUpdates(
            in: allInCollection, moving: sourceID, relativeTo: targetID, side: side
        )
        guard !updates.isEmpty else { return }
        let changing = allInCollection.filter { updates[$0.id] != nil }
        guard !changing.isEmpty else { return }
        clipEditor.edit(changing) { $0.collectionOrder = updates[$0.id] }
    }

    private func copyAsFile(_ item: ClipboardItem) {
        guard appState.writeAsFile(item) != nil else { return }
        appState.noteCopied(item, in: modelContext)
        Announcer.announce("Copied as file")
    }

    private func pasteAsFile(_ item: ClipboardItem) {
        guard !appState.isHistoryLockedNow(), let payloadKind = appState.writeAsFile(item) else { return }
        appState.notePastedInBackground(item, in: modelContext)
        appState.close(.paste(item, payloadKind))
    }
}
