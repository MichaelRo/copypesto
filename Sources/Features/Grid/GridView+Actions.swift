// SPDX-License-Identifier: MIT
import AppKit
import OSLog
import PestoCore
import SwiftData
import SwiftUI

extension GridView {
    // MARK: - Keyboard handlers

    func handleEscape() {
        if appState.shelfAuthentication != nil {
            appState.finishShelfAuthentication(success: false)
            return
        }
        quickLookController.reconcileWithPanel()
        if quickLookController.isOpen {
            quickLookController.close()
            return
        }
        if HoverCardHost.shared.closeForEscape() { return }
        if isPinnedHost {
            // Floating window: Escape clears selection; search dismissal is handled by onEscapeFromSearch.
            selection.clear()
            return
        }
        if selection.isEmpty {
            appState.close()
        } else {
            selection.clear()
        }
    }

    func handleReturn() {
        if copyOnly {
            guard focusedIndex < displayedItems.count else { return }
            appState.writeItem(displayedItems[focusedIndex])
            return
        }
        if selection.count > 1 {
            pasteSelectedOneByOne()
        } else {
            guard focusedIndex < cachedFilteredItems.count else { return }
            selectItem(cachedFilteredItems[focusedIndex])
        }
    }

    /// Show in History from a learned rule: focuses and scrolls to the clip once the shelf holds it (ADR 0003).
    func focusPendingClip() {
        guard !isPinnedHost, let id = appState.pendingFocusClipID,
              let index = cachedFilteredIDs.firstIndex(of: id) else { return }
        focusClip(id, at: index)
        appState.pendingFocusClipID = nil
    }

    func focusClip(_ id: UUID, at index: Int) {
        setDisplayLimit(ShelfPagination.limitToInclude(index: index, currentLimit: displayLimit))
        focusedIndex = index
        focusedID = id
        scrollTrigger.request = ShelfScrollRequest(id: id, animated: false)
    }

    func setDisplayLimit(_ limit: Int) {
        displayLimit = limit
        let expectedCount = min(cachedFilteredItems.count, limit)
        if displayedItems.count != expectedCount {
            let next = Array(cachedFilteredItems.prefix(limit))
            displayedItems = next
            displayedIndexByID = Dictionary(
                next.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first }
            )
        }
    }

    func scrollToFocused(animated: Bool = true) {
        guard displayedItems.indices.contains(focusedIndex) else { return }
        scrollTrigger.request = ShelfScrollRequest(id: displayedItems[focusedIndex].id, animated: animated)
    }

    /// UI-test only: a screen's worth of cards at a time, so each is drawn once on the way (a jump to the end draws
    /// only the last few). Writes `walk-done` when the last clip is reached.
    func walkShelfToEnd() {
        Task { @MainActor in
            var index = 0
            while index < displayedItems.count - 1 {
                index = min(index + 6, displayedItems.count - 1)
                focusedIndex = index
                scrollToFocused()
                try? await Task.sleep(for: .milliseconds(60))
            }
            try? await Task.sleep(for: .milliseconds(500))
            let marker = AppPaths.supportDirectory.appendingPathComponent("walk-done")
            try? Data("\(displayedItems.count)".utf8).write(to: marker)
        }
    }

    /// To the edge, not to the first clip's id: a clip copied while the shelf was closed arrives in the same update
    /// that opens it, and the id of the clip that *was* first left the new one off screen.
    func scrollToStart() {
        scrollTrigger.scrollToStart(firstItemID: displayedItems.first?.id)
    }

    /// The same row stays on screen and shows the new collection's clips: it starts at the first clip, offset toward
    /// the
    /// side the new collection's chip is on and clear, and eases in. A row thrown away and rebuilt (what `.id` on the
    /// scroll view did) re-ran every card's tasks and kept two rows alive during the move.
    func collectionSwitched(from old: UUID?, to new: UUID?) {
        scrollToStart()
        // With Reduce Motion the row simply shows the new clips: no dip, no ease.
        guard Motion.animation(ShelfMotion.switchEase) != nil else { return }
        let order: [UUID?] = [nil] + pinboards.map { Optional($0.id) }
        let direction = ShelfMotion.switchDirection(order: order, from: old, to: new)
        var instant = Transaction()
        instant.disablesAnimations = true
        withTransaction(instant) {
            collectionTransition.shift = (layoutDirection == .rightToLeft ? -direction : direction)
                * ShelfMotion.collectionSlide
            collectionTransition.opacity = 0
        }
        // Both writes in one turn would be one transaction that ends where it began. The return waits one frame, so the
        // row is drawn once at the start and then eased in.
        collectionSwitchTask?.cancel()
        collectionSwitchTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(16))
            guard !Task.isCancelled else { return }
            withAnimation(Motion.animation(ShelfMotion.switchEase)) {
                collectionTransition.shift = 0
                collectionTransition.opacity = 1
            }
        }
    }

    func pasteNth(_ number: Int) {
        let index = number - 1
        guard displayedItems.indices.contains(index) else { return }
        focusedIndex = index
        scrollToFocused()
        if copyOnly {
            appState.writeItem(displayedItems[index])
        } else {
            selectItem(displayedItems[index])
        }
    }

    /// ⌘I: the Clip Inspector for the focused clip (ADR 0016); the shelf stays open behind it.
    func showFocusedDetails() {
        guard displayedItems.indices.contains(focusedIndex) else { return }
        showDetails(of: displayedItems[focusedIndex])
    }

    /// The details of any clip; a secret's text is edited only from Edit Text, which its card offers after a Show with
    /// Touch ID (`revealedIDs` holds the cover's reveals, which ask for nothing).
    func showDetails(of item: ClipboardItem) {
        appState.openTextEditor?(item, false)
    }

    @ViewBuilder
    var backgroundContextMenu: some View {
        let board = pinboards.first { $0.id == appState.selectedCollectionID }
        if let board, board.isSnippetsSmartCollection {
            Button("New Snippet\u{2026}") { appState.openNewSnippet?() }
        } else {
            let targetID = board.flatMap { $0.isSmart ? nil : $0.id }
            Button("New Clip\u{2026}") { appState.openNewClip?(targetID) }
            Button("New Snippet\u{2026}") { appState.openNewSnippet?() }
        }
    }

    /// Return in the search field pastes the focused result, so a search can be finished without the mouse.
    func handleReturnFromSearch() {
        let hasQuery = !appState.searchText.trimmingCharacters(in: .whitespaces).isEmpty
        let hasFilters = !appState.searchTypeFilter.isEmpty || appState.searchDateFilter != .all
            || appState.searchSensitiveOnly || appState.searchRemoteOnly
        // A sentence that finds nothing is a request, not a term: Return asks (⌘Return asks whatever it finds).
        if appState.offersAsk,
           AskHeuristic.returnAsks(text: appState.searchText, resultCount: cachedFilteredItems.count)
        {
            Task { await appState.askPesto() }
            return
        }
        guard hasQuery || hasFilters, !cachedFilteredItems.isEmpty else { return }
        let index = min(max(focusedIndex, 0), cachedFilteredItems.count - 1)
        selectItem(cachedFilteredItems[index])
    }

    /// ⇧Return in the search field: the focused result, as plain text.
    func pastePlainFromSearch() {
        guard !copyOnly, !cachedFilteredItems.isEmpty else { return }
        let index = min(max(focusedIndex, 0), cachedFilteredItems.count - 1)
        let item = cachedFilteredItems[index]
        guard ShelfKeyGate.plainPasteAllowed(for: item.type) else { return }
        selectItemWithTransform(item, transform: .stripFormatting)
    }

    /// ⌥Return in the search field: toggle selection of the focused result without leaving search.
    func toggleSelectionFromSearch() {
        guard !copyOnly, !cachedFilteredItems.isEmpty else { return }
        let index = min(max(focusedIndex, 0), cachedFilteredItems.count - 1)
        selection.toggle(cachedFilteredItems[index].id)
    }

    func selectAllShown() {
        guard !copyOnly else { return }
        selection.selectAll(cachedFilteredIDs)
    }

    func handleSpace() {
        quickLookController.reconcileWithPanel()
        if quickLookController.isOpen { return quickLookController.close() }
        guard !copyOnly else { return }
        guard focusedIndex < cachedFilteredItems.count else { return }
        selection.toggle(cachedFilteredItems[focusedIndex].id)
    }

    /// The whole text of an ordinary clip, so a long document is summarized and not its first 500 characters. A secret
    /// stays masked (the model never sees it), and a clip too big to decrypt on the main thread falls back to its
    /// preview, which the answer then says.
    private func aiSource(for item: ClipboardItem) -> (text: String, totalCharacters: Int?)? {
        guard item.sensitivityRaw == nil, DetailPopoverContent.canRead(byteSize: item.byteSize) else {
            return (item.gridPreview, item.textLength)
        }
        guard let text = ClipText.full(of: item) else { return nil }
        return (text, nil)
    }

    func runAIAction(_ action: AIAction, on item: ClipboardItem) {
        guard action == .describeImage else {
            guard let source = aiSource(for: item) else {
                appState.cancelAIWork(clearLoading: false)
                appState.aiResult = AIResult(
                    action: action, sourcePreview: item.gridPreview,
                    result: String(localized: "That clip couldn\u{2019}t be read."),
                    isError: true
                )
                appState.aiIsLoading = false
                return
            }
            appState.runAIAction(
                action, text: source.text, totalCharacters: source.totalCharacters,
                isProtected: item.sensitivityRaw != nil, sourceItemID: item.id,
                fullLength: item.textLength > 0 ? item.textLength : nil
            )
            return
        }
        appState.runImageDescription(itemID: item.id, container: modelContext.container)
    }

    /// No results offers Ask Pesto on AI-capable Macs or when rules extract filters (ADR 0005, ADR 0009, UX-5).
    var offersAskOnNoResults: Bool {
        guard emptyState == .noResults, !copyOnly, appState.offersAsk else { return false }
        return AIAvailability.current.presentation != .hidden
            || RuleBasedQueryInterpreter().interpret(effectiveSearchText).hasFilters
    }

    var noResultsAdvice: NoResultsAdvice? {
        guard emptyState == .noResults else { return nil }
        let apps = isSearchActiveHere ? appState.searchSourceFilter.sorted().map {
            SourceIconCache.shared.displayName(forBundleID: $0) ?? $0
        } : []
        return NoResultsAdvice.make(
            query: effectiveSearchText.trimmingCharacters(in: .whitespaces),
            kinds: isSearchActiveHere ? Set(appState.searchTypeFilter.compactMap(ClipboardType.init(rawValue:))) : [],
            date: isSearchActiveHere ? appState.searchDateFilter : .all,
            appNames: apps,
            sensitiveOnly: isSearchActiveHere && appState.searchSensitiveOnly,
            remoteOnly: isSearchActiveHere && appState.searchRemoteOnly,
            showsHidden: isSearchActiveHere && appState.showHiddenNSFW,
            scopeName: appState.showPinnedOnly
                ? String(localized: "Pinned")
                : pinboards.first { $0.id == appState.selectedCollectionID }?.name
        )
    }

    func apply(_ action: NoResultsAdvice.Action) {
        appState.clearForNoResults(action)
    }

    func handleClick(_ click: ShelfClick, item: ClipboardItem) {
        let extendsSelection = !NSEvent.modifierFlags.isDisjoint(with: [.command, .shift])
        let route = ShelfTap.route(
            copyOnly: copyOnly, pastesOnClick: pasteImmediately,
            hasSelection: !selection.isEmpty,
            extendsSelection: extendsSelection, click: click
        )
        if !isPinnedHost { appState.noteShelfClick(click, tap: route) }
        switch route {
        case .copy:
            copyToPasteboard(item)
            flash(item.id)
        case .toggleSelection: selection.toggle(item.id)
        case .focus:
            if let index = displayedItems.firstIndex(where: { $0.id == item.id }) { focusedIndex = index }
        case .paste:
            selectItem(item)
            flash(item.id)
        case .ignore: break
        }
    }

    /// Only the floating window stays open after a click, so only there does the card answer with a wash.
    private func flash(_ id: UUID) {
        guard isPinnedHost else { return }
        flashSaved(id)
    }

    // MARK: - Single-item paste (existing flow)

    static let pasteLogger = Logger(subsystem: AppIdentity.logSubsystem, category: "paste")

    func selectItem(_ item: ClipboardItem) {
        let route = ShelfPaste.route(
            isLocked: appState.isHistoryLockedNow(), isPasting: isPasting, pinnedWindow: pasteImmediately,
            copyOnly: copyOnly
        )
        guard route != .ignore else {
            if !appState.isHistoryLockedNow() {
                Self.pasteLogger.warning("[paste] selectItem blocked — isPasting guard active")
            }
            return
        }
        if route == .copy {
            // Return in the copy-only floating window's search took the shelf's paste route (found mapping every
            // Return, docs/design/search-and-return.md); it copies, as Return on its cards does.
            copyToPasteboard(item)
            flash(item.id)
            return
        }
        isPasting = true
        Self.pasteLogger.log("[paste] selectItem called pasteImmediately=\(pasteImmediately, privacy: .public)")
        if route == .inPlace {
            // Pinned-window flow: keep the panel visible, route through executePasteItem
            // which captures focus and runs the paste task without touching isOverlayVisible.
            appState.notePasted(item, in: modelContext)
            appState.shelfPasteTally[item.id, default: 0] += 1
            appState.pasteInPlace?(item)
            // Release the guard after the focus-capture / write window has elapsed so
            // the user can pick a second card quickly. 500 ms matches FocusRestoration
            // already-frontmost sleep + a small safety margin.
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(600))
                isPasting = false
            }
            return
        }
        guard let payloadKind = shelfActions.writeItem(item) else {
            isPasting = false
            return
        }
        appState.notePastedInBackground(item, in: modelContext)
        Self.pasteLogger.log("[paste] closing the shelf to paste")
        selection.clear()
        appState.close(.paste(item, payloadKind))
    }

    func selectItemWithTransform(_ item: ClipboardItem, transform: TextTransform) {
        guard !appState.isHistoryLockedNow(),
              item.sensitivityRaw == nil || transform == .stripFormatting else { return }
        guard let transformed = transformedText(of: item, by: transform) else {
            if !transform.isStructuredOnly {
                appState.showUserMessage(
                    String(localized: "Couldn\u{2019}t paste this clip. Its saved data will not open.")
                )
            }
            return
        }
        shelfActions.writeText(transformed, item.sensitivityRaw != nil)
        appState.notePastedInBackground(item, in: modelContext, plainText: transform == .stripFormatting)
        selection.clear()
        appState.close(.paste(item, .text(transformed)))
    }

    func copyItemWithTransform(_ item: ClipboardItem, transform: TextTransform) {
        guard !appState.isHistoryLockedNow(), item.sensitivityRaw == nil else { return }
        guard let transformed = transformedText(of: item, by: transform) else {
            if !transform.isStructuredOnly {
                appState.showUserMessage(
                    String(localized: "Couldn\u{2019}t copy this clip. Its saved data will not open.")
                )
            }
            return
        }
        shelfActions.writeText(transformed, false)
        appState.noteCopied(item, in: modelContext)
    }

    /// Structured transforms (JSON, Markdown, Cleaned Command) are made from the stored clip by `StructuredPaste`,
    /// which refuses what it may not read; nil writes nothing and says nothing.
    private func transformedText(of item: ClipboardItem, by transform: TextTransform) -> String? {
        if transform.isStructuredOnly {
            return StructuredPaste.result(of: transform, for: item)
        }
        return extractText(from: item).map { transform.apply(to: $0, language: item.detectedLanguage) }
    }

    /// Copies the clip as it is and moves it to the front, unless nothing was written (locked, or a blob that will not
    /// open).
    func copyFocused() {
        if canPasteAll, selectedItems.count > 1, !appState.isHistoryLockedNow() {
            copySelectedJoined()
            return
        }
        guard displayedItems.indices.contains(focusedIndex) else { return }
        if copyToPasteboard(displayedItems[focusedIndex]) {
            Announcer.announce("Copied")
        }
    }

    @discardableResult
    func copyToPasteboard(_ item: ClipboardItem) -> Bool {
        guard appState.writeItem(item) != nil else { return false }
        appState.noteCopied(item, in: modelContext)
        return true
    }

    func extractText(from item: ClipboardItem) -> String? {
        ClipText.full(of: item)
    }

    func assignShortcut(_ slot: Int?, toClip id: UUID) {
        Task {
            await appState.attempt("Couldn’t save the shortcut") {
                _ = try await appState.unlockedStorage?.assignHotkeySlot(slot, to: id)
            }
        }
    }

    /// ⌘Return: Show or Hide the focused clip when it is covered.
    func showFocusedHidden() {
        // Nothing of the selection to show or hide on the shelf (a search can hide all of it): the focused clip.
        if selection.count > 1, !revealPlan(orderedSelection).isEmpty {
            toggleReveal(orderedSelection)
            return
        }
        guard displayedItems.indices.contains(focusedIndex) else { return }
        showRequest = ShowRequest(itemID: displayedItems[focusedIndex].id)
    }

    // MARK: - Save Image and Copy As

    func allowsQuickLook(for item: ClipboardItem) -> Bool {
        !item.isDeleted && !appState.isHistoryLockedNow() && !appState.isWithheldByCollectionLock(item)
            && ShelfKeyGate.quickLookAllowed(
                isHidden: item.sensitivityRaw != nil,
                isFilteredContent: item.isNSFW,
                isPendingAnalysis: item.analysisPending,
                isCoveredForSharing: isPrivacyBlurred
            )
    }

    /// ⌘Y: Quick Look on the focused clip; nothing opens for a clip that is covered.
    func quickLookFocused() {
        keyboardRevealedID = nil
        quickLookController.reconcileWithPanel()
        if quickLookController.isOpen { return quickLookController.close() }
        guard displayedItems.indices.contains(focusedIndex) else { return }
        let item = displayedItems[focusedIndex]
        guard allowsQuickLook(for: item) else { return }
        quickLookController.toggle(item: item, container: modelContext.container) { allowsQuickLook(for: item) }
    }

    /// ⇧Return: the focused clip's text, pasted without formatting.
    func pastePlainFocused() {
        guard !copyOnly, displayedItems.indices.contains(focusedIndex) else { return }
        let item = displayedItems[focusedIndex]
        guard ShelfKeyGate.plainPasteAllowed(for: item.type) else { return }
        selectItemWithTransform(item, transform: .stripFormatting)
    }

    /// ⌘S on the focused clip. Returns false when there is nothing to save, so the key reaches the search field or
    /// the app underneath untouched.
    func saveFocusedImage() -> Bool {
        guard displayedItems.indices.contains(focusedIndex) else { return false }
        let item = displayedItems[focusedIndex]
        guard ImageExport.keyboardSaveAllowed(
            isImage: item.type == .image,
            isFilteredContent: item.isNSFW,
            isHidden: item.sensitivity != nil,
            isPendingAnalysis: item.analysisPending,
            isCoveredForSharing: isPrivacyBlurred
        ) else { return false }
        saveImage(item)
        return true
    }

    func saveImage(_ item: ClipboardItem) {
        guard canExportOrShare(item) else { return }
        guard let blob = item.blob, let data = blob.decryptedData() else {
            Announcer.announce("Couldn’t save the picture")
            return
        }
        let chosen = ImageExport.saveFolder(
            chosenPath: AppDefaults.store.value(for: Setting.pictureSaveFolder), downloads: AppPaths.downloadsDirectory
        ) { url in
            var isDirectory: ObjCBool = false
            return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) && isDirectory.boolValue
                && FileManager.default.isWritableFile(atPath: url.path)
        }
        let folder = chosen.folder
        let url = ImageExport.destination(
            in: folder,
            base: ImageExport.baseName(title: item.customTitle, date: .now),
            fileExtension: ImageExport.fileExtension(forUTI: blob.mimeType)
        ) { FileManager.default.fileExists(atPath: $0.path) }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try data.write(to: url, options: .withoutOverwriting)
            Announcer.announce(
                chosen.usedFallback
                    ? "Saved \(url.lastPathComponent) to Downloads, because the chosen folder is not available"
                    : "Saved \(url.lastPathComponent) to \(folder.lastPathComponent)"
            )
            flashSaved(item.id)
        } catch {
            Self.pasteLogger.error("Save Image failed: \(error.localizedDescription, privacy: .public)")
            Announcer.announce("Couldn’t save the picture")
        }
    }

    private func canCopyLive(_ item: ClipboardItem) -> Bool {
        !item.isDeleted && !appState.isHistoryLockedNow() && !appState.isWithheldByCollectionLock(item)
    }

    func copyText(_ item: ClipboardItem, _ text: String, protected: Bool = false) {
        guard canCopyLive(item) else { return }
        let isProtected = protected || item.sensitivityRaw != nil
        appState.writeText(text, protected: isProtected)
        appState.noteCopied(item, in: modelContext)
        Announcer.announce(isProtected ? "Copied" : "Copied \(text)")
    }

    /// Copy Recognized Text (ADR 0009): the text becomes a clip of its own and the picture stays where it is.
    @discardableResult
    func copyRecognizedText(_ item: ClipboardItem) -> Bool {
        guard appState.copyRecognizedText(of: item) else { return false }
        Announcer.announce("Copied")
        return true
    }

    func copyImageData(_ data: Data, from item: ClipboardItem) {
        guard canCopyLive(item), let image = NSImage(data: data) else { return }
        copyImage(image, from: item)
    }

    func copyImage(_ image: NSImage, from item: ClipboardItem) {
        guard canCopyLive(item) else { return }
        appState.writeImage(image, protected: item.sensitivityRaw != nil)
        appState.noteCopied(item, in: modelContext)
        Announcer.announce("Copied image")
    }

    func flashSaved(_ id: UUID) {
        flashedID = id
        Task {
            try? await Task.sleep(for: .milliseconds(450))
            if flashedID == id { flashedID = nil }
        }
    }

    func handleOverlayVisibilityChange(_ visible: Bool) {
        guard !isPinnedHost else { return }
        keyboardRevealedID = nil
        pointerOrigin = nil
        scrollState.pointerHasMoved = false
        if visible {
            displayLimit = Self.initialDisplayLimit
            syncFilterIfNeeded(isUpdate: false)
            if appState.shelfContextWasStale { selection.clear() }
            if appState.shelfContextWasStale
                || focusedID == nil
                || cachedFilteredIDs.first != firstIDAtClose
            {
                scrollToStart()
                focusedIndex = 0
            } else {
                focusedIndex = ShelfFocus.resolvedIndex(
                    focusedID: focusedID,
                    previousIndex: focusedIndex,
                    in: cachedFilteredIDs
                )
            }
            setDisplayLimit(ShelfPagination.limitToInclude(index: focusedIndex, currentLimit: displayLimit))
            let initialFocused = cachedFilteredIDs.indices.contains(focusedIndex)
                ? cachedFilteredIDs[focusedIndex] : nil
            appState.focusedClipID = initialFocused
            isPasting = false
            appState.isDragging = false
            appState.draggingItemID = nil
            cardInsertion.clear()
            ShelfAnnouncement.opened(clipCount: cachedFilteredItems.count, isLocked: appState.isHistoryLocked)
        } else {
            pendingDelete = nil
            firstIDAtClose = cachedFilteredIDs.first
            appState.filterChipCursor = nil
            appState.isEditingCollection = false
            appState.isCreatingCollection = false
        }
    }
}
