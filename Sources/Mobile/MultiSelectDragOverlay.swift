// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI
import UIKit

/// Native `UIDragInteraction` overlay activated only when dragging 1 of N (> 1) selected cards in multi-select mode,
/// so single-card tap/contextMenu/scroll stay untouched while multi-select drags carry all N clips with UIKit's
/// native stacked platter, count badge, and deterministic `sessionDidEnd` cleanup.
struct MultiSelectDragOverlay: UIViewRepresentable {
    let leadItemID: UUID
    let appState: MobileAppState
    let library: LibraryModel
    let nsfwMode: NSFWMode
    let onTap: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(
            leadItemID: leadItemID,
            appState: appState,
            library: library,
            nsfwMode: nsfwMode,
            onTap: onTap
        )
    }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        let drag = UIDragInteraction(delegate: context.coordinator)
        drag.isEnabled = true
        view.addInteraction(drag)
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap))
        view.addGestureRecognizer(tap)
        return view
    }

    func updateUIView(_: UIView, context: Context) {
        context.coordinator.leadItemID = leadItemID
        context.coordinator.appState = appState
        context.coordinator.library = library
        context.coordinator.nsfwMode = nsfwMode
        context.coordinator.onTap = onTap
    }

    @MainActor
    final class Coordinator: NSObject, UIDragInteractionDelegate {
        var leadItemID: UUID
        var appState: MobileAppState
        var library: LibraryModel
        var nsfwMode: NSFWMode
        var onTap: () -> Void

        init(
            leadItemID: UUID,
            appState: MobileAppState,
            library: LibraryModel,
            nsfwMode: NSFWMode,
            onTap: @escaping () -> Void
        ) {
            self.leadItemID = leadItemID
            self.appState = appState
            self.library = library
            self.nsfwMode = nsfwMode
            self.onTap = onTap
        }

        @objc
        func handleTap() {
            onTap()
        }

        func dragInteraction(_: UIDragInteraction, itemsForBeginning _: any UIDragSession) -> [UIDragItem] {
            guard !appState.isHistoryLockedNow(), let store = appState.historyStore else { return [] }
            let storedLocked = AppDefaults.store.value(for: Setting.lockedCollections)
            let lock = appState.secretReveal.collectionLock(locked: storedLocked)
            let orderedIDs = Self.orderedDragIDs(
                lead: leadItemID,
                selected: library.selectedClipIDs,
                visibleOrder: library.visibleResultIDs
            )
            var dragItems: [UIDragItem] = []
            var startedIDs: Set<UUID> = []
            for id in orderedIDs {
                guard let item = store.item(for: id),
                      appState.canUseBeforeExpiry(item),
                      lock.admits(collectionID: item.collectionID, in: item.collectionID) else { continue }
                let concealment = appState.secretReveal.concealment(for: item, nsfwMode: nsfwMode)
                guard concealment.allowsDrag else { continue }
                let isInLockedCollection = item.collectionID.map { lock.isLocked($0) } ?? false
                let allowsExternal = concealment.allowsExternalDrag && !isInLockedCollection
                let state = appState
                let provider = ClipDrag.lazyProvider(
                    for: item,
                    container: state.historyContainer,
                    allowsExternal: allowsExternal,
                    resolvePolicy: { [weak state] in
                        guard let state, !state.isHistoryLockedNow(),
                              !state.secretReveal.isHiddenByHand else { return nil }
                        let mode = NSFWMode(rawValue: AppDefaults.store.value(for: Setting.nsfwMode)) ?? .blur
                        return SealedClipLoader.Policy(
                            lockedCollectionIDs: LockedCollections.current(),
                            requiresNonSecret: !state.secretReveal.isShown(id),
                            nsfwMode: mode,
                            isNSFWRevealed: state.secretReveal.isNSFWShown(id),
                            rejectsCredentials: true
                        )
                    }
                )
                dragItems.append(UIDragItem(itemProvider: provider))
                startedIDs.insert(id)
            }
            if !startedIDs.isEmpty {
                library.draggingClipID = leadItemID
                library.draggingClipIDs = startedIDs
            }
            return dragItems
        }

        func dragInteraction(_: UIDragInteraction, session _: any UIDragSession, didEndWith _: UIDropOperation) {
            library.draggingClipID = nil
            library.draggingClipIDs = []
        }

        static func orderedDragIDs(lead: UUID, selected: Set<UUID>, visibleOrder: [UUID]) -> [UUID] {
            guard selected.contains(lead), selected.count > 1 else { return [lead] }
            let ordered = visibleOrder.filter { selected.contains($0) }
            let extras = selected.subtracting(ordered).sorted { $0.uuidString < $1.uuidString }
            let all = ordered + extras
            // Put the lead card first so UIKit uses it as the top platter of the stack.
            return [lead] + all.filter { $0 != lead }
        }
    }
}
