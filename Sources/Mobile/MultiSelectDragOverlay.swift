// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI
import UIKit

/// Native `UIDragInteraction` overlay activated only when dragging 1 of N (> 1) selected cards in multi-select mode,
/// so single-card tap/contextMenu/scroll stay untouched while multi-select drags carry all N clips with UIKit's
/// native stacked platter, count badge, safe concealed preview, and deterministic `sessionDidEnd` cleanup.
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
        view.isAccessibilityElement = false
        view.accessibilityElementsHidden = true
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

        func dragInteraction(_ interaction: UIDragInteraction, itemsForBeginning _: any UIDragSession) -> [UIDragItem] {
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
                      !item.isDeleted,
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
                              !state.secretReveal.isCoveredForPrivacy(id) else { return nil }
                        let selection = NSFWMode.Selection(
                            displayModeRaw: AppDefaults.store.value(for: Setting.nsfwMode),
                            strict: AppDefaults.store.value(for: Setting.skipSensitiveMedia)
                        )
                        return SealedClipLoader.Policy(
                            lockedCollectionIDs: LockedCollections.current(),
                            requiresNonSecret: !state.secretReveal.isShownNow(id, in: state.historyStore),
                            shownContentHash: state.secretReveal.shown[id],
                            nsfwMode: selection.displayMode,
                            isNSFWRevealed: state.secretReveal.isNSFWShown(id),
                            rejectsCredentials: true
                        )
                    }
                )
                let dragItem = UIDragItem(itemProvider: provider)
                let platter = Self.makePreview(
                    for: item,
                    concealed: concealment.isConcealed || item.analysisPending,
                    coveredForPrivacy: appState.secretReveal.isCoveredForPrivacy(id),
                    in: interaction.view
                )
                dragItem.previewProvider = { platter }
                dragItems.append(dragItem)
                startedIDs.insert(id)
            }
            if !startedIDs.isEmpty {
                activeDragRetainer = self
                library.draggingClipID = leadItemID
                library.draggingClipIDs = startedIDs
            }
            return dragItems
        }

        /// Retains this delegate across off-screen cell recycling until UIKit finishes the active drag session so
        /// `library.clearDrag()` is guaranteed to run even if the lead cell scrolls out of the viewport.
        private var activeDragRetainer: Coordinator?

        func dragInteraction(_: UIDragInteraction, session _: any UIDragSession, didEndWith _: UIDropOperation) {
            activeDragRetainer = nil
            library.clearDrag()
        }

        private static func makePreview(
            for item: ClipboardItem, concealed: Bool, coveredForPrivacy: Bool, in hostView: UIView?
        )
        -> UIDragPreview {
            let symbolName = concealed ? "lock.fill" : item.type.presentation.symbolName
            let title: String
            if concealed {
                title = (coveredForPrivacy || item.analysisPending || item.sensitivityRaw == nil)
                    ? String(localized: "Hidden clip")
                    : String(localized: "Secret")
            } else if let custom = item.customTitle?.trimmingCharacters(in: .whitespacesAndNewlines), !custom.isEmpty {
                title = custom
            } else {
                let firstLine = item.displayPreviewText
                    .components(separatedBy: .newlines)
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                    .first(where: { !$0.isEmpty }) ?? ""
                title = firstLine.isEmpty ? item.type.presentation.label : firstLine
            }

            let container = makePlatterView(
                symbolName: symbolName,
                title: title,
                traits: hostView?.traitCollection ?? .current,
                semantic: hostView?.semanticContentAttribute ?? .unspecified
            )
            let params = UIDragPreviewParameters()
            params.visiblePath = UIBezierPath(roundedRect: container.bounds, cornerRadius: 12)
            return UIDragPreview(view: container, parameters: params)
        }

        private static func makePlatterView(
            symbolName: String,
            title: String,
            traits: UITraitCollection,
            semantic: UISemanticContentAttribute
        )
        -> UIView {
            let container = UIView()
            container.translatesAutoresizingMaskIntoConstraints = false
            container.semanticContentAttribute = semantic
            container.backgroundColor = .secondarySystemGroupedBackground
            container.layer.cornerRadius = 12
            container.layer.cornerCurve = .continuous
            container.layer.borderWidth = 1
            container.layer.borderColor = UIColor.separator.resolvedColor(with: traits).cgColor

            let icon = UIImageView(image: UIImage(systemName: symbolName))
            icon.translatesAutoresizingMaskIntoConstraints = false
            icon.tintColor = .secondaryLabel
            icon.contentMode = .scaleAspectFit

            let label = UILabel()
            label.translatesAutoresizingMaskIntoConstraints = false
            label.text = title
            label.font = .preferredFont(forTextStyle: .subheadline)
            label.adjustsFontForContentSizeCategory = true
            label.textColor = .label
            label.lineBreakMode = .byTruncatingTail
            label.numberOfLines = 1

            container.addSubview(icon)
            container.addSubview(label)
            NSLayoutConstraint.activate([
                icon.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 12),
                icon.centerYAnchor.constraint(equalTo: container.centerYAnchor),
                icon.widthAnchor.constraint(equalToConstant: 20),
                icon.heightAnchor.constraint(equalToConstant: 20),
                label.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 8),
                label.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -12),
                label.topAnchor.constraint(equalTo: container.topAnchor, constant: 10),
                label.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -10),
                container.widthAnchor.constraint(lessThanOrEqualToConstant: 240),
                container.widthAnchor.constraint(greaterThanOrEqualToConstant: 140),
                container.heightAnchor.constraint(greaterThanOrEqualToConstant: 44)
            ])
            let targetSize = container.systemLayoutSizeFitting(
                CGSize(width: 240, height: UIView.layoutFittingCompressedSize.height),
                withHorizontalFittingPriority: UILayoutPriority(50),
                verticalFittingPriority: UILayoutPriority(50)
            )
            container.translatesAutoresizingMaskIntoConstraints = true
            container.frame = CGRect(origin: .zero, size: CGSize(
                width: min(max(ceil(targetSize.width), 140), 240),
                height: max(ceil(targetSize.height), 44)
            ))
            container.layoutIfNeeded()
            return container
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
