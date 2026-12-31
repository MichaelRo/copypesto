// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

extension LibraryGrid {
    var commandRouterSyncKey: [Int] {
        [
            listing.ids.prefix(LibraryQuickCopy.slots.upperBound).hashValue,
            listing.ids.count,
            store.revision,
            library.filter.scope.hashValue,
            library.isSelecting ? 1 : 0,
            library.isSearching ? 1 : 0,
            library.openClipID?.hashValue ?? 0,
            focusedClip?.hashValue ?? 0,
            LibraryQuickCopy.hasModalPresentation(library: library, appState: appState) ? 1 : 0,
            appState.isHistoryLocked ? 1 : 0,
            appState.keyRecoveryState != nil ? 1 : 0,
            appState.secretReveal.isContentCovered ? 1 : 0,
            lockedScope?.hashValue ?? 0,
            horizontalSizeClass == .compact ? 1 : 0
        ]
    }

    var listCommandActions: ListCommandActions {
        let quickCopy = copyAtSlotClosure()
        return ListCommandActions(
            newNote: newNoteClosure(),
            search: searchClosure(),
            toggleDetail: toggleDetailClosure(),
            copySelected: library.isSelecting ? copySelectedClosure() : nil,
            copyAtSlot: quickCopy,
            quickCopyCount: quickCopy == nil ? 0 : min(listing.ids.count, LibraryQuickCopy.slots.upperBound),
            openSettings: openSettingsClosure()
        )
    }

    func admittedFocusedItem(
        _ id: UUID, allowingCompactDetail: Bool = false, checkLockNow: Bool = false
    )
    -> ClipboardItem? {
        let locked = checkLockNow ? appState.isHistoryLockedNow() : appState.isHistoryLocked
        guard !locked,
              appState.keyRecoveryState == nil,
              !appState.secretReveal.isContentCovered,
              lockedScope == nil,
              canRunGridCommand(allowingCompactDetail: allowingCompactDetail),
              listing.indexByID[id] != nil,
              let item = store.item(for: id),
              !item.isDeleted else { return nil }
        let activeCollectionID: UUID? = if case let .collection(cid) = library.filter.scope { cid } else { nil }
        let lock = appState.secretReveal.collectionLock(locked: lockedCollectionsStored)
        guard lock.admits(collectionID: item.collectionID, in: activeCollectionID) else { return nil }
        return item
    }

    var focusedClipCommands: ClipCommandActions? {
        guard let id = focusedClip, let item = admittedFocusedItem(id) else { return nil }
        return ClipCommandActions(
            isPinned: item.isPinned,
            copy: {
                guard let current = admittedFocusedItem(id, checkLockNow: true) else { return }
                Task {
                    guard await appState.copyAsync(current) else { return }
                    library.didCopy(current.id)
                    Announcer.announce(String(localized: "Copied"))
                }
            },
            togglePin: {
                guard admittedFocusedItem(id, checkLockNow: true) != nil else { return }
                Task { await appState.togglePin(id) }
            },
            delete: {
                guard admittedFocusedItem(id, checkLockNow: true) != nil else { return }
                library.pendingDelete = id
            }
        )
    }

    func toggleDetail() {
        if library.openClipID != nil {
            library.openClipID = nil
        } else if let focusedClip, admittedFocusedItem(focusedClip, allowingCompactDetail: true) != nil {
            library.open(focusedClip)
        }
    }

    private func canRunGridCommand(allowingCompactDetail: Bool = false) -> Bool {
        guard !appState.isHistoryLocked, appState.keyRecoveryState == nil,
              !LibraryQuickCopy.hasModalPresentation(library: library, appState: appState) else { return false }
        if !allowingCompactDetail, library.openClipID != nil, horizontalSizeClass == .compact {
            return false
        }
        return true
    }

    private func newNoteClosure() -> (() -> Void)? {
        guard canRunGridCommand() else { return nil }
        return {
            guard !appState.isHistoryLockedNow(), canRunGridCommand() else { return }
            library.isComposing = true
        }
    }

    private func searchClosure() -> (() -> Void)? {
        guard canRunGridCommand() else { return nil }
        return {
            guard !appState.isHistoryLockedNow(), canRunGridCommand() else { return }
            library.isSearching = true
        }
    }

    private func toggleDetailClosure() -> (() -> Void)? {
        guard canRunGridCommand(allowingCompactDetail: true) else { return nil }
        let hasValidTarget = library.openClipID != nil
            || focusedClip.flatMap { admittedFocusedItem($0, allowingCompactDetail: true) } != nil
        guard hasValidTarget else { return nil }
        return {
            guard !appState.isHistoryLockedNow(), canRunGridCommand(allowingCompactDetail: true) else { return }
            toggleDetail()
        }
    }

    private func openSettingsClosure() -> (() -> Void)? {
        guard canRunGridCommand() else { return nil }
        return {
            guard !appState.isHistoryLockedNow(), canRunGridCommand() else { return }
            library.openSettings()
        }
    }

    private func copyAtSlotClosure() -> ((Int) -> Void)? {
        guard !LibraryQuickCopy.isBlocked(library: library, appState: appState, lockedScope: lockedScope) else {
            return nil
        }
        let topNine = Array(listing.ids.prefix(LibraryQuickCopy.slots.upperBound))
        guard !topNine.isEmpty else { return nil }
        let activeCollectionID: UUID? = if case let .collection(id) = library.filter.scope { id } else { nil }
        return { slot in
            guard !LibraryQuickCopy.isBlocked(library: library, appState: appState, lockedScope: lockedScope),
                  let id = LibraryQuickCopy.clipID(forSlot: slot, in: topNine),
                  let item = store.item(for: id) else { return }
            let lock = appState.secretReveal.collectionLock(locked: lockedCollectionsStored)
            guard lock.admits(collectionID: item.collectionID, in: activeCollectionID) else { return }
            Task {
                guard await appState.copyAsync(item) else { return }
                library.didCopy(item.id)
                Announcer.announce(String(localized: "Copied"))
            }
        }
    }

    private func copySelectedClosure() -> (() -> Void)? {
        guard canRunGridCommand(),
              !appState.secretReveal.isContentCovered,
              lockedScope == nil,
              !library.isSearching,
              library.openClipID == nil,
              library.textEdit == nil,
              library.snippetEditor == nil else { return nil }
        let listing = listing
        let activeCollectionID: UUID? = if case let .collection(id) = library.filter.scope { id } else { nil }
        return {
            guard !appState.isHistoryLockedNow(),
                  canRunGridCommand(),
                  !appState.secretReveal.isContentCovered,
                  lockedScope == nil,
                  !library.selectedClipIDs.isEmpty else { return }
            let lock = appState.secretReveal.collectionLock(locked: lockedCollectionsStored)
            let selected = MobileSelectionBar.orderedSelection(
                ids: library.selectedClipIDs, in: store, indexByID: listing.indexByID
            ).filter { lock.admits(collectionID: $0.collectionID, in: activeCollectionID) }
            let hasNonTextual = selected.contains { $0.type != .text && $0.type != .code }
            let textual = selected.filter { $0.type == .text || $0.type == .code }
            if hasNonTextual, selected.count >= 2 {
                let notice = String(localized: "Copy All joins text clips only.")
                appState.tell(notice)
                Announcer.announce(notice)
                return
            }
            guard textual.count >= 2 else { return }
            if appState.copyJoined(textual) { library.endSelection() }
        }
    }
}
