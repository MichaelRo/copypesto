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
            scrollTrigger: scrollTrigger,
            cardSize: cardDimensions,
            isRTL: layoutDirection == .rightToLeft,
            itemCount: { displayedItems.count },
            itemIDAt: { displayedItems.indices.contains($0) ? displayedItems[$0].id : nil },
            indexOfItem: { displayedIndexByID[$0] }
        )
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

    struct CardRowContext {
        let collections: [CollectionRef]
        let showsFirstCopyTime: Bool
        let isBlurred: Bool
        let detailSuppressed: Bool
        let cardSettings: CardSettings
        let acceptsReorderDrop: Bool
    }

    /// One card. What it can ask the shelf to do arrives through `cardActions` in the environment, built once for the
    /// whole row; only the values that differ per card are parameters.
    @ViewBuilder
    func cardView(for item: ClipboardItem, at idx: Int, context: CardRowContext) -> some View {
        if detail.isLight {
            LightCard(item: item, isFocused: idx == focusedIndex)
        } else {
            fullCard(for: item, at: idx, context: context)
        }
    }

    private func fullCard(for item: ClipboardItem, at idx: Int, context: CardRowContext) -> some View {
        let isSuggested = appState.shelfSuggestion?.targetClipID == item.id
            && !context.isBlurred
            && !appState.isHistoryLocked
        return ClipboardCard(
            item: item,
            isFocused: idx == focusedIndex,
            focusAnchor: focusAnchor,
            shortcutNumber: idx < 9 ? idx + 1 : nil,
            revealsDetail: DetailPopoverPolicy.keyboardReveals(itemID: item.id, revealedID: keyboardRevealedID),
            detailSuppressed: context.detailSuppressed,
            scrollState: scrollState,
            isSelected: selection.contains(item.id),
            showRequest: showRequest,
            isFlashing: flashedID == item.id,
            unavailableHotkeySlots: appState.hotkeyController.unavailableSlots,
            isPrivacyBlurred: context.isBlurred,
            availableCollections: context.collections,
            revealedFromOutside: revealedIDs.contains(item.id),
            secretRevealedFromOutside: appState.revealedSecretIDs.contains(item.id),
            previewsAllowed: !appState.isHistoryLocked,
            mayFetchPreview: { [weak appState] in appState?.isHistoryLockedNow() == false },
            resolveDragPolicy: dragPolicyResolver(for: item.id),
            hideSecretsGeneration: hideSecretsGeneration,
            canRevealHidden: appState.authenticationAvailability == .available,
            isSuggested: isSuggested,
            showsFirstCopyTime: context.showsFirstCopyTime,
            inCollection: appState.selectedCollectionID != nil,
            isPinned: item.isPinned, isRemote: item.isRemote || item.syncOrigin != nil,
            analysisPending: item.analysisPending,
            byteSize: item.byteSize,
            detectedLanguage: item.detectedLanguage,
            settings: context.cardSettings
        )
        .equatable()
        .overlay(alignment: cardInsertionBar?.target == item.id && cardInsertionBar?
            .side == .before ? .leading : .trailing)
        {
            if let bar = cardInsertionBar, bar.target == item.id {
                RoundedRectangle(cornerRadius: 1)
                    .fill(accent)
                    .frame(width: 2)
                    .padding(.vertical, 8)
                    .offset(x: bar.side == .before ? -5 : 5)
            }
        }
        .modifier(ConditionalCardDropModifier(
                isActive: context.acceptsReorderDrop,
                appState: appState,
                targetID: item.id,
                cardWidth: cardDimensions.width,
                canReorder: context.showsFirstCopyTime,
                insertionBar: $cardInsertionBar,
                onReorder: { sourceID, side in
                    reorderItem(from: sourceID, relativeTo: item.id, side: side)
                }
            ))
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
                guard let text = ClipText.full(of: item),
                      let decoding = JWTDecoder.decode(text) else { return .unreadable }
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
            dragStarted: { item in
                appState.draggingPinboardID = nil
                appState.isDragging = true
                appState.draggingItemID = item.id
                Task { @MainActor in
                    while !Task.isCancelled {
                        do { try await Task.sleep(for: .seconds(3)) } catch { return }
                        switch DragStateFallback.decide(
                            stillThisDrag: appState.draggingItemID == item.id,
                            buttonDown: NSEvent.pressedMouseButtons & 1 == 1
                        ) {
                        case .checkAgain:
                            continue
                        case .clear:
                            appState.draggingItemID = nil
                            if appState.draggingPinboardID == nil { appState.isDragging = false }
                            return
                        case .stop:
                            return
                        }
                    }
                }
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

    var cardRow: some View {
        // Subscribe only to in-place media state changes (`analysisPending`, `byteSize`), never broad metadata saves.
        _ = appState.historyStore?.mediaRevision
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
        let indexByID = displayedIndexByID
        return LazyHStack(spacing: 8) {
            ForEach(displayedItems, id: \.id) { item in
                let idx = indexByID[item.id] ?? 0
                cardView(for: item, at: idx, context: rowContext)
                    // A new text is a new card: the main context's merge alone does not redraw it (ADR 0016).
                        .id(TextArrival.drawnKey(of: item))
                        .id(item.id)
                        .transition(.scale(scale: 0.92).combined(with: .opacity))
            }
            if cachedFilteredItems.count > displayedItems.count {
                Color.clear
                    .frame(width: 1, height: 1)
                    .accessibilityHidden(true)
                    .onAppear {
                        let nextLimit = ShelfPagination.nextLimit(
                            after: displayLimit,
                            total: cachedFilteredItems.count
                        )
                        guard nextLimit > displayLimit else { return }
                        setDisplayLimit(nextLimit)
                    }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Clipboard cards")
        .environment(\.cardActions, actions)
        .environment(\.clipEditor, editor)
    }

    func dragPolicyResolver(for itemID: UUID) -> @MainActor @Sendable () -> SealedClipLoader.Policy? {
        { [weak appState] in
            guard let appState, !appState.isHistoryLockedNow(),
                  !appState.isContentCovered(
                      screenSharingPrivacy: AppDefaults.store.value(for: Setting.screenSharingPrivacy)
                  ) else { return nil }
            let mode = NSFWMode(rawValue: AppDefaults.store.value(for: Setting.nsfwMode)) ?? .blur
            return SealedClipLoader.Policy(
                lockedCollectionIDs: LockedCollections.current(),
                requiresNonSecret: !appState.revealedSecretIDs.contains(itemID),
                nsfwMode: mode,
                isNSFWRevealed: revealedIDs.contains(itemID),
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

private struct ConditionalCardDropModifier: ViewModifier {
    let isActive: Bool
    let appState: AppState
    let targetID: UUID
    let cardWidth: CGFloat
    let canReorder: Bool
    @Binding var insertionBar: CollectionReorder.InsertionBar?
    let onReorder: (UUID, CollectionReorder.Side) -> Void

    private static let dropTypes: [String] = [
        DragTypes.clipIDType,
        UTType.utf8PlainText.identifier, UTType.plainText.identifier,
        UTType.png.identifier, UTType.tiff.identifier, UTType.fileURL.identifier,
        UTType.data.identifier
    ]

    func body(content: Content) -> some View {
        content.overlay {
            if isActive {
                Color.clear
                    .contentShape(.rect)
                    .onDrop(
                        of: Self.dropTypes,
                        delegate: CardReorderDropDelegate(
                            appState: appState,
                            targetID: targetID,
                            cardWidth: cardWidth,
                            canReorder: canReorder,
                            insertionBar: $insertionBar,
                            onReorder: onReorder
                        )
                    )
            }
        }
    }
}

private struct CardReorderDropDelegate: DropDelegate {
    let appState: AppState
    let targetID: UUID
    let cardWidth: CGFloat
    let canReorder: Bool
    @Binding var insertionBar: CollectionReorder.InsertionBar?
    let onReorder: (UUID, CollectionReorder.Side) -> Void

    func validateDrop(info _: DropInfo) -> Bool {
        canReorder && appState.draggingItemID != nil && appState.draggingItemID != targetID
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        guard canReorder, let sourceID = appState.draggingItemID, sourceID != targetID else { return nil }
        let side = CollectionReorder.Side.at(x: info.location.x, width: cardWidth)
        let next = CollectionReorder.InsertionBar(target: targetID, side: side)
        if insertionBar != next { insertionBar = next }
        return DropProposal(operation: .move)
    }

    func dropExited(info _: DropInfo) {
        if insertionBar?.target == targetID { insertionBar = nil }
    }

    func performDrop(info: DropInfo) -> Bool {
        defer {
            insertionBar = nil
            appState.draggingItemID = nil
            appState.isDragging = false
        }
        guard canReorder, let sourceID = appState.draggingItemID, sourceID != targetID else { return false }
        let side = CollectionReorder.Side.at(x: info.location.x, width: cardWidth)
        onReorder(sourceID, side)
        return true
    }
}
