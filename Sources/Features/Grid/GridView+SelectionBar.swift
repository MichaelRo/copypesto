// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import SwiftUI

extension GridView {
    // MARK: - Selection action bar

    var showsSelectionBar: Bool {
        !copyOnly && (
            selection.count > 1
                || selection.hiddenCount(shown: cachedFilteredIDs) > 0
                || (isSearchActiveHere && !selection.isEmpty)
        )
    }

    var selectedItems: [ClipboardItem] {
        clips(selection.inPickOrder)
    }

    var canPasteAll: Bool {
        Self.canJoin(selectedItems)
    }

    static func canJoin(_ items: [ClipboardItem]) -> Bool {
        items.count > 1 && items.allSatisfy { $0.type == .text || $0.type == .code }
    }

    var actionBar: some View {
        let ids = selection.inPickOrder
        return SelectionActionBar(
            count: ids.count,
            hiddenCount: selection.hiddenCount(shown: cachedFilteredIDs),
            isSearchActive: isSearchActiveHere,
            canPasteAll: Self.canJoin(clips(ids)),
            onPasteAll: pasteAllSelected,
            onPasteOneByOne: pasteSelectedOneByOne,
            onDelete: { pendingDelete = selection.inPickOrder },
            pinPins: willPin(ids),
            revealPlan: revealPlan(ids),
            sensitivityPlan: sensitivityPlan(ids),
            canTreatAsSecret: !treatAsSecretTargets(ids).isEmpty,
            collections: pinboards.filter(CollectionTargets.accepts).map {
                CollectionRef(id: $0.id, name: $0.name, symbolName: $0.symbolName)
            },
            onPin: { togglePin(selection.inPickOrder) },
            onReveal: { toggleReveal(selection.inPickOrder) },
            onSensitive: { markSensitive(selection.inPickOrder) },
            onTreatAsSecret: { treatAsSecret(selection.inPickOrder) },
            onMark: { setMark($0, on: selection.inPickOrder) },
            onMove: { moveClips(selection.inPickOrder, to: $0) },
            onNewCollection: { beginNewCollection(selection.inPickOrder) }
        )
    }

    // MARK: - Delete

    /// The Delete key: the selection, or the focused clip.
    func requestDeleteForKey() {
        let focused = displayedItems.indices.contains(focusedIndex) ? displayedItems[focusedIndex].id : nil
        let targets = ShelfDeletion.targets(selection: selection.inPickOrder, focused: focused)
        if !targets.isEmpty { pendingDelete = targets }
    }

    /// A card's own Delete: the selection when the card is part of one, otherwise that card.
    func requestDelete(ofCard id: UUID) {
        pendingDelete = ShelfDeletion.targets(selection: selection.inPickOrder, requestedFor: id)
    }

    /// A card's Mark menu: the selection when the card is part of one, otherwise that card, as one Undo step. A chosen
    /// color marks them all unless all have it (`ClipMark.choosing`); nil is Remove Mark.
    func setMark(_ chosen: ClipMark?, forCard id: UUID) {
        setMark(chosen, on: targets(ofCard: id))
    }

    /// How many of these clips ⌘Z can bring back: excludes large, expiring, credential, or pending items.
    func undoableDeletionCount(_ ids: [UUID]) -> Int {
        UndoPolicy.holdable(clips(ids)).count
    }

    func confirmDelete() {
        guard let ids = pendingDelete else { return }
        pendingDelete = nil
        deleteSelected(ids)
    }

    func deleteSelected(_ ids: [UUID]) {
        guard !appState.isHistoryLockedNow() else { return }
        quickLookController.close()
        let mark = appState.undoHistory?.recordedCount ?? 0
        Task {
            await appState.attempt("Couldn’t delete the selected clips") {
                if let storage = appState.unlockedStorage {
                    let count = try await StorageWork.offMain {
                        try await storage.deleteItems(ids: ids, reason: .user)
                    }
                    await AutoBackupSettings().lowerBaseline(by: count, remaining: (try? storage.clipCount()) ?? 0)
                    appState.offerUndo(since: mark)
                }
            }
        }
        selection.clear()
    }

    /// ⌘C with several clips selected copies them the way Paste All pastes them: joined together.
    func copySelectedJoined() {
        guard !appState.isHistoryLockedNow() else { return }
        let chosen = selectedItems
        guard let joined = ClipJoin.join(chosen) else {
            if chosen.count > 1 {
                appState.showUserMessage(
                    String(localized: "Couldn\u{2019}t copy these clips. Saved data will not open.")
                )
            }
            return
        }
        appState.writeText(joined.text, protected: joined.isProtected)
        let included = Array(chosen.prefix(max(0, chosen.count - joined.leftOut)))
        appState.noteCopiedBatch(included, in: modelContext)
        if joined.leftOut > 0 {
            appState.showUserMessage("Copy takes up to 10 MB of text. The first clips you selected were copied.")
        }
        Announcer.announce("Copied")
    }

    // MARK: - Paste All

    func pasteAllSelected() {
        guard canPasteAll, !appState.isHistoryLockedNow() else { return }
        guard !isPasting else { return }
        isPasting = true
        let chosen = selectedItems
        guard let representative = chosen.first, let joined = ClipJoin.join(chosen) else {
            if chosen.count > 1 {
                appState.showUserMessage(
                    String(localized: "Couldn\u{2019}t paste these clips. Saved data will not open.")
                )
            }
            isPasting = false
            return
        }
        if joined.leftOut > 0 {
            appState.showUserMessage(
                "Paste All takes up to 10 MB of text. The first clips you selected were pasted."
            )
        }
        appState.writeText(joined.text, protected: joined.isProtected)
        let included = Array(chosen.prefix(max(0, chosen.count - joined.leftOut)))
        appState.notePastedBatchInBackground(included, in: modelContext)
        // Use the first selected item as the representative — its expiresAt is checked
        // by handleOverlayHidden, and since these clips typically have no TTL it no-ops.
        selection.clear()
        appState.close(.paste(representative, .text(joined.text)))
    }

    // MARK: - Paste One by One

    func pasteSelectedOneByOne() {
        guard !appState.isHistoryLockedNow() else { return }
        let (chosen, leftOut) = PasteStack.limited(selectedItems, byteSize: \.byteSize)
        if leftOut > 0 {
            appState.showUserMessage(
                "Paste One by One takes \(CountText.clips(PasteStack.maxItems)) or 50 MB. The first ones are in it."
            )
        }
        let stackItems = chosen.compactMap { PasteStack.Item(clip: $0) }
        guard stackItems.count == chosen.count else {
            appState.showUserMessage(
                String(localized: "Couldn\u{2019}t paste this clip. Its saved data will not open.")
            )
            return
        }

        guard stackItems.count > 1 else { return }

        let sources = chosen.map {
            StackSnippetSource(id: $0.id, isSnippet: $0.isTemplate, remembered: $0.metadata.fieldMemory ?? [:])
        }
        Task {
            if !appState.isOverlayVisible {
                appState.pasteCoordinator.focusRestoration.capture()
            }
            guard let ready = await appState.expandedStackItems(stackItems, sources: sources),
                  !appState.isHistoryLockedNow() else { return }
            let stack = PasteStack(items: ready)
            selection.clear()

            // Activate the stack — AppDelegate's overlay-hidden handler will paste item 1.
            appState.activeStack = stack
            UsageEvidenceStore().record(.pasteOneByOneUsed)
            appState.close(.startStack)
        }
    }

    /// Paste Lines / Cells One by One (ADR 0009): one clip's parts become a stack, started like Paste One by One. A
    /// secret's parts stay protected and are pasted without being shown. Snippets expand their fill-ins once up front
    /// before splitting into lines or cells.
    func pasteSplitOneByOne(_ item: ClipboardItem, by split: StackSplit) {
        guard !appState.isHistoryLockedNow(), !appState.isWithheldByCollectionLock(item) else { return }
        guard let text = StackSplit.wholeText(of: item) else {
            appState.showUserMessage("Couldn\u{2019}t paste this clip. Its saved data will not open.")
            return
        }
        let isProtected = item.sensitivityRaw != nil
        if item.isTemplate {
            let source = StackSnippetSource(
                id: item.id, isSnippet: true, remembered: item.metadata.fieldMemory ?? [:]
            )
            let templateItem = PasteStack.Item(
                previewText: item.gridPreview, payloadKind: .text(text), isProtected: isProtected
            )
            Task {
                if !appState.isOverlayVisible {
                    appState.pasteCoordinator.focusRestoration.capture()
                }
                guard let ready = await appState.expandedStackItems([templateItem], sources: [source]),
                      let expanded = ready.first else { return }
                guard !appState.isHistoryLockedNow(), !appState.isWithheldByCollectionLock(item) else { return }
                let resolvedText: String = switch expanded.payloadKind {
                case let .text(str), let .richText(str): str
                case .nonText: text
                }
                startSplitStack(from: resolvedText, by: split, isProtected: isProtected, captureFocus: false)
            }
            return
        }
        startSplitStack(from: text, by: split, isProtected: isProtected, captureFocus: true)
    }

    private func startSplitStack(from text: String, by split: StackSplit, isProtected: Bool, captureFocus: Bool) {
        let (chosen, leftOut) = PasteStack.Item.parts(of: text, by: split, isProtected: isProtected)
        guard chosen.count > 1 else { return }
        if leftOut > 0 {
            appState.showUserMessage(
                "Paste One by One takes \(CountText.clips(PasteStack.maxItems)) or 50 MB. The first ones are in it."
            )
        }
        if captureFocus, !appState.isOverlayVisible {
            appState.pasteCoordinator.focusRestoration.capture()
        }
        selection.clear()
        appState.activeStack = PasteStack(items: chosen)
        UsageEvidenceStore().record(.pasteOneByOneUsed)
        appState.close(.startStack)
    }

    // MARK: - Pinboard cycling (⌘[ / ⌘])

    /// A press switches at once. Presses that follow within `ShelfMotion.cycleCoalesce` (a held key repeats every 30
    /// ms, and
    /// a switch costs more than that) are added up and applied as one switch when the window ends, so the shelf lands
    /// on
    /// the right collection without drawing every one it passed.
    func cyclePinboard(forward: Bool) {
        let key = PerfSignposts.shelf.begin("collectionKey")
        pendingCycleSteps += forward ? 1 : -1
        let sinceLast = ContinuousClock.now - lastCycleApplied
        if sinceLast >= ShelfMotion.cycleCoalesce {
            applyPendingCycle()
        } else if cycleTask == nil {
            cycleTask = Task { @MainActor in
                try? await Task.sleep(for: ShelfMotion.cycleCoalesce - sinceLast)
                cycleTask = nil
                applyPendingCycle()
            }
        }
        key.endAfterNextCommit()
    }

    /// Placeholders during quick switches (`SwitchQualityPolicy`). Off with VoiceOver, which would hear nothing while
    /// the
    /// row is light, and in a UI-test launch, whose tests read the cards a moment after a key, unless a benchmark is
    /// recording; `alwaysFull` is the benchmark's way to compare.
    private var adaptsSwitchQuality: Bool {
        let configuration = RuntimeConfiguration.current
        let allowed = configuration.mode != .uiTest || configuration.recordsPerfTimeline
        return allowed && !NSWorkspace.shared.isVoiceOverEnabled && !ShelfExperiments.shared.isOn("alwaysFull")
    }

    private enum CycleTarget: Equatable {
        case all, pinned, collection(UUID)
    }

    private func applyPendingCycle() {
        let steps = pendingCycleSteps
        pendingCycleSteps = 0
        lastCycleApplied = .now
        let hasPinned = appState.showPinnedOnly || appState.historyStore?.hasPinned(
            hidesSensitive: hidesSensitiveClips, collectionLock: appState.collectionLock
        ) == true
        var targets: [CycleTarget] = [.all]
        if hasPinned { targets.append(.pinned) }
        targets.append(contentsOf: pinboards.map { .collection($0.id) })
        guard steps != 0 else { return }
        let active: CycleTarget = appState.showPinnedOnly
            ? .pinned
            : appState.selectedCollectionID.map(CycleTarget.collection) ?? .all
        let current = targets.firstIndex(of: active) ?? 0
        let next = ((current + steps) % targets.count + targets.count) % targets.count
        let switching = PerfSignposts.shelf.begin("collectionSwitch")
        defer { switching.endAfterNextCommit() }
        let quality = adaptsSwitchQuality ? switchPolicy.quality(at: .now) : .full
        detail.isLight = quality == .light
        settleTask?.cancel()
        let started = ContinuousClock.now
        CommitClock.afterNextCommit(from: started) { millis in switchPolicy.committed(quality, millis: millis) }
        if quality == .light {
            settleTask = Task { @MainActor in
                try? await Task.sleep(for: switchPolicy.settle)
                guard !Task.isCancelled else { return }
                withAnimation(Motion.animation(.pestoQuick)) { detail.isLight = false }
            }
        }
        // Filtered here, in the same step as the switch: left to `onChange` the first frame built the new row from the
        // previous collection's clips and the right ones replaced them a frame later.
        switch targets[next] {
        case .all:
            appState.showPinnedOnly = false
            appState.selectedCollectionID = nil
        case .pinned:
            appState.showPinnedOnly = true
        case let .collection(id):
            appState.selectedCollectionID = id
        }
        displayLimit = Self.initialDisplayLimit
        let filtering = PerfSignposts.shelf.begin("collectionFilter")
        let filtered = computeFiltered()
        filtering.end()
        let applying = PerfSignposts.shelf.begin("collectionApply")
        applyFiltered(filtered, isUpdate: true)
        applying.end()
        appliedFilterKey = filterKey
    }
}
