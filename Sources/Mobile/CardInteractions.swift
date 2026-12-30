// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// A card drags out only when nothing covers it (`CardConcealment`); the content is opened when the drag starts, not
/// while the card draws.
struct CardDragSource: ViewModifier {
    let card: ClipCard

    func body(content: Content) -> some View {
        if card.concealment.allowsDrag {
            content.onDrag {
                let state = card.appState
                let stored = AppDefaults.store.value(for: Setting.lockedCollections)
                let lock = state.secretReveal.collectionLock(locked: stored)
                let collectionID = card.item.collectionID
                guard !state.isHistoryLockedNow(), state.canUseBeforeExpiry(card.item), card.concealment.allowsDrag,
                      lock.admits(collectionID: collectionID, in: collectionID) else { return NSItemProvider() }
                let isInLockedCollection = collectionID.map { lock.isLocked($0) } ?? false
                let allowsExternal = card.concealment.allowsExternalDrag && !isInLockedCollection
                return ClipDrag.lazyProvider(
                    for: card.item,
                    container: state.historyContainer,
                    allowsExternal: allowsExternal,
                    allowsNSFW: !card.concealment.isNSFWBlurred,
                    isAllowed: { [weak state] in
                        guard let state else { return false }
                        return !state.isHistoryLockedNow()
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
            .accessibilityAction {
                if selecting {
                    card.library.toggleSelection(item.id)
                } else {
                    card.copy()
                }
            }
            .accessibilityAction(named: Text(card.appState.canEditText(item) ? "Edit" : "Details")) {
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
            .accessibilityAction(named: Text("Delete")) { card.delete() }
    }

    private func canShow(_ item: ClipboardItem, concealment: CardConcealment) -> Bool {
        card.isCoveredForPrivacy || concealment.isNSFWBlurred || (item.sensitivityRaw != nil && concealment.isConcealed)
    }

    private func canHide(_ item: ClipboardItem) -> Bool {
        (item.sensitivityRaw != nil && card.appState.secretReveal.isShown(item.id))
            || (item.isNSFW && card.appState.secretReveal.isNSFWShown(item.id))
    }

    private func offersRecognizedText(_ item: ClipboardItem, concealment: CardConcealment) -> Bool {
        item.type == .image && !concealment.isConcealed && card.appState.copyOffer(for: item).offersRecognizedText
    }

    private func hint(selecting: Bool) -> LocalizedStringKey {
        if selecting { return "Selects or deselects the clip." }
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
