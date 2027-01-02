// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// A card drags out only when nothing covers it (`CardConcealment`); the content is opened when the drag starts, not
/// while the card draws.
struct CardDragSource: ViewModifier {
    let card: ClipCard

    func body(content: Content) -> some View {
        let isMultiSelectDrag = card.concealment.allowsDrag
            && card.library.isSelecting
            && card.library.selection.contains(card.item.id)
            && card.library.selection.count > 1
        if isMultiSelectDrag {
            content.overlay {
                MultiSelectDragOverlay(
                    leadItemID: card.item.id,
                    appState: card.appState,
                    library: card.library,
                    nsfwMode: card.nsfwMode,
                    onTap: { card.library.toggleSelection(card.item.id) }
                )
                .accessibilityHidden(true)
            }
        } else if card.concealment.allowsDrag {
            content.onDrag {
                let state = card.appState
                let stored = AppDefaults.store.value(for: Setting.lockedCollections)
                let lock = state.secretReveal.collectionLock(locked: stored)
                let collectionID = card.item.collectionID
                guard !state.isHistoryLockedNow(), state.canUseBeforeExpiry(card.item), card.concealment.allowsDrag,
                      lock.admits(collectionID: collectionID, in: collectionID) else { return NSItemProvider() }
                let isInLockedCollection = collectionID.map { lock.isLocked($0) } ?? false
                let allowsExternal = card.concealment.allowsExternalDrag && !isInLockedCollection
                let itemID = card.item.id
                card.library.draggingClipID = itemID
                return ClipDrag.lazyProvider(
                    for: card.item,
                    container: state.historyContainer,
                    allowsExternal: allowsExternal,
                    resolvePolicy: { [weak state] in
                        guard let state, !state.isHistoryLockedNow(),
                              !state.secretReveal.isCoveredForPrivacy(itemID) else { return nil }
                        let selection = NSFWMode.Selection(
                            displayModeRaw: AppDefaults.store.value(for: Setting.nsfwMode),
                            strict: AppDefaults.store.value(for: Setting.skipSensitiveMedia)
                        )
                        return SealedClipLoader.Policy(
                            lockedCollectionIDs: LockedCollections.current(),
                            requiresNonSecret: !state.secretReveal.isShownNow(itemID, in: state.historyStore),
                            shownContentHash: state.secretReveal.shown[itemID],
                            nsfwMode: selection.displayMode,
                            isNSFWRevealed: state.secretReveal.isNSFWShown(itemID),
                            rejectsCredentials: true
                        )
                    }
                )
            }
        } else {
            content
        }
    }
}

/// One VoiceOver element per card: what it is, what it says (only the mask when covered), where it came from, its age
/// and its pin. Activating it copies, as a tap does.
struct CardAccessibility: ViewModifier {
    let card: ClipCard

    func body(content: Content) -> some View {
        let item = card.item
        let concealment = card.concealment
        let selecting = card.library.isSelecting
        let summary = ClipSummary.make(
            item,
            concealment: concealment,
            coveredForPrivacy: card.isCoveredForPrivacy,
            peerDeviceNames: card.appState.peerDeviceNames,
            sourceApp: card.appState.sourceApps.entry(for: item.sourceAppLook.bundleID)
        )
        let age = CardAge.spoken(interval: CardAge.interval(for: item, inCollection: false))
        let hidesCollection = card.isCoveredForPrivacy || concealment.isNSFWBlurred || item.analysisPending
        content
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(CardSpeech.label(
                kind: item.type.presentation.label, summary: ClipSummary.spokenTitle(summary, of: item),
                source: summary.source, age: age,
                isPinned: item.isPinned, mark: card.markDisplay?.spoken,
                collectionName: hidesCollection ? nil : card.collectionBadge?.name
            ))
            .accessibilityHint(
                Text(hint(selecting: selecting))
            )
            .accessibilityAddTraits(.isButton)
            .accessibilityAddTraits(selecting && card.isSelected ? .isSelected : [])
            .accessibilityValue(Text(verbatim: card.pickNumber.map { String(localized: "number \($0)") } ?? ""))
            .accessibilityAction { card.tap() }
            .modifier(OptionalAction(name: "Copy", isOffered: card.showsCopyButton) { card.copy() })
            .accessibilityAction(named: Text(card.appState.canEditTextLightweight(item) ? "Edit" : "Details")) {
                if card.appState.canEditText(item) {
                    card.library.openForTyping(item.id)
                } else {
                    card.library.open(item.id)
                }
            }
            .modifier(OptionalAction(
                name: "Copy Recognized Text",
                isOffered: offersRecognizedText(item, concealment: concealment)
            ) {
                Task { await card.appState.copyRecognizedText(of: item) }
            })
            .accessibilityAction(named: Text(item.isPinned ? "Unpin" : "Pin")) { card.togglePin() }
            .modifier(OptionalAction(
                name: "Share", isOffered: !concealment.isConcealed && item.type != .file
            ) { card.share() })
            .modifier(OptionalAction(name: "Show", isOffered: canShow(item, concealment: concealment)) { card.show() })
            .modifier(OptionalAction(name: "Hide", isOffered: canHide(item)) { card.hide() })
            .modifier(OptionalAction(name: "Move Earlier", isOffered: canMoveEarlier) { moveEarlier() })
            .modifier(OptionalAction(name: "Move Later", isOffered: canMoveLater) { moveLater() })
            .accessibilityAction(named: Text("Delete")) { card.delete() }
    }

    private var canMoveEarlier: Bool {
        !card.appState.isHistoryLocked
            && !card.appState.secretReveal.isContentCovered
            && card.reorder?.earlierID != nil
    }

    private var canMoveLater: Bool {
        !card.appState.isHistoryLocked
            && !card.appState.secretReveal.isContentCovered
            && card.reorder?.laterID != nil
    }

    private func moveEarlier() {
        guard let reorder = card.reorder, let earlier = reorder.earlierID else { return }
        if card.moveInCollection(relativeTo: earlier, side: .before, collectionID: reorder.collectionID) {
            Announcer.announce(String(localized: "Moved earlier"))
        }
    }

    private func moveLater() {
        guard let reorder = card.reorder, let later = reorder.laterID else { return }
        if card.moveInCollection(relativeTo: later, side: .after, collectionID: reorder.collectionID) {
            Announcer.announce(String(localized: "Moved later"))
        }
    }

    private func canShow(_ item: ClipboardItem, concealment: CardConcealment) -> Bool {
        card.isCoveredForPrivacy || concealment.isNSFWBlurred || (item.sensitivityRaw != nil && concealment.isConcealed)
    }

    private func canHide(_ item: ClipboardItem) -> Bool {
        (item.sensitivityRaw != nil && card.appState.secretReveal.isShown(item))
            || (item.isNSFW && card.appState.secretReveal.isNSFWShown(item.id))
    }

    private func offersRecognizedText(_ item: ClipboardItem, concealment: CardConcealment) -> Bool {
        item.type == .image && !concealment.isConcealed && RecognizedText.hasText(item)
    }

    private func hint(selecting: Bool) -> LocalizedStringKey {
        if selecting { return "Selects or deselects the clip." }
        if card.appearance.tapAction == .open { return "Opens the clip." }
        return card.item.type == .file ? "Says where the file is." : "Copies the clip."
    }
}

private struct OptionalAction: ViewModifier {
    let name: LocalizedStringKey
    let isOffered: Bool
    let action: () -> Void

    func body(content: Content) -> some View {
        if isOffered {
            content.accessibilityAction(named: Text(name), action)
        } else {
            content
        }
    }
}

/// A card's identity in the grid: its clip and that clip's content, so an edited card is a new view.
struct SelectionAwareCard: View {
    let item: ClipboardItem
    let width: CGFloat
    let height: CGFloat?
    let collections: [Pinboard]
    let isFocused: Bool
    let collectionBadge: CardCollectionBadge?
    let nsfwMode: NSFWMode
    let appearance: ClipCard.Appearance
    let reorder: ClipCard.ReorderContext?
    var isDisplayed: Bool?
    let revision: ClipCard.Revision
    @Environment(LibraryModel.self) private var library

    var body: some View {
        // Multi-select drags use `UIDragInteraction` (`MultiSelectDragOverlay`) whose `session:didEndWith:` clears
        // `draggingClipIDs` deterministically; single-card `.onDrag` relies on UIKit's native lift feedback so a
        // cancelled or Split-View external drag never leaves a card stuck dimmed.
        let isDimmed = library.draggingClipIDs.contains(item.id)
        ClipCard(
            item: item, width: width, height: height, collections: collections, isFocused: isFocused,
            collectionBadge: collectionBadge,
            pickNumber: library.isSelecting ? library.selection.number(of: item.id) : nil,
            nsfwMode: nsfwMode, appearance: appearance, reorder: reorder, isDisplayed: isDisplayed, revision: revision
        )
        .equatable()
        .opacity(isDimmed ? DragVisualTokens.sourceDimmedOpacity : 1)
        .animation(Motion.animation(.pestoQuick), value: isDimmed)
    }
}
