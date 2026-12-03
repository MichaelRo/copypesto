// SPDX-License-Identifier: MIT
import PestoCore
import SwiftData
import SwiftUI

/// Floating bulk-action bar shown while multi-select mode is active in the iOS library.
struct MobileSelectionBar: View {
    let collections: [Pinboard]
    let listing: LibraryListing.Result
    @Environment(MobileAppState.self) private var appState
    @Environment(LibraryModel.self) private var library
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var isConfirmingBulkDelete = false

    private var count: Int {
        library.selectedClipIDs.count
    }

    private func orderedSelectedItems(in store: HistoryStore?) -> [ClipboardItem] {
        guard let store, !library.selectedClipIDs.isEmpty else { return [] }
        let indexByID = listing.indexByID
        return library.selectedClipIDs
            .sorted { (indexByID[$0] ?? .max) < (indexByID[$1] ?? .max) }
            .compactMap { store.item(for: $0) }
    }

    var body: some View {
        let selected = orderedSelectedItems(in: appState.historyStore)
        let textual = selected.filter { $0.type == .text || $0.type == .code }
        let anyUnpinned = selected.contains { !$0.isPinned }
        let allVisibleCount = listing.ids.count
        let selectAllButton = Button(
            count == allVisibleCount && allVisibleCount > 0 ? "Deselect" : "Select All"
        ) {
            if count == allVisibleCount {
                library.selectedClipIDs = []
            } else {
                library.selectAll(listing.ids)
            }
        }
        .font(.subheadline)
        .disabled(allVisibleCount == 0)

        let countText = Text("\(count) clips selected")
            .font(.subheadline.weight(.semibold))
            .monospacedDigit()
            .lineLimit(1)

        Group {
            if typeSize.isAccessibilitySize {
                VStack(spacing: 6) {
                    HStack(spacing: 8) {
                        selectAllButton
                        Spacer(minLength: 4)
                        countText
                    }
                    HStack(spacing: 12) {
                        actionButtons(selected: selected, textual: textual, anyUnpinned: anyUnpinned)
                    }
                }
            } else {
                HStack(spacing: 10) {
                    selectAllButton
                    countText
                    Spacer(minLength: 4)
                    actionButtons(selected: selected, textual: textual, anyUnpinned: anyUnpinned)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .mobileGlassChrome(in: .capsule, interactive: true)
        .frame(maxWidth: 560)
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
        .transition(.move(edge: .bottom).combined(with: .opacity))
        .confirmationDialog(
            String(localized: "Delete \(count) clips?"),
            isPresented: $isConfirmingBulkDelete,
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) { deleteSelected() }
        }
    }

    @ViewBuilder
    private func actionButtons(
        selected: [ClipboardItem], textual: [ClipboardItem], anyUnpinned: Bool
    )
    -> some View {
        if textual.count >= 2 {
            Button {
                if appState.copyJoined(textual) {
                    library.endSelection()
                }
            } label: {
                Image(systemName: "doc.on.doc")
                    .frame(minWidth: TouchTarget.minimum, minHeight: TouchTarget.minimum)
            }
            .accessibilityLabel(String(localized: "Copy All"))
            .accessibilityIdentifier(MobileAccessibilityID.copyAllButton)
        }

        moveMenu(selected)

        markMenu(selected)
        sensitiveButton(selected)

        Button {
            let ids = selected.map(\.id)
            let pin = anyUnpinned
            Task {
                await appState.setPinned(ids, pinned: pin)
                library.endSelection()
            }
        } label: {
            Image(systemName: anyUnpinned ? "pin" : "pin.slash")
                .frame(minWidth: TouchTarget.minimum, minHeight: TouchTarget.minimum)
        }
        .disabled(library.selectedClipIDs.isEmpty)
        .accessibilityLabel(String(localized: anyUnpinned ? "Pin" : "Unpin"))

        Button(role: .destructive) {
            if count > 1 {
                isConfirmingBulkDelete = true
            } else {
                deleteSelected()
            }
        } label: {
            Image(systemName: "trash")
                .frame(minWidth: TouchTarget.minimum, minHeight: TouchTarget.minimum)
        }
        .disabled(library.selectedClipIDs.isEmpty)
        .accessibilityLabel(String(localized: "Delete"))
    }

    private func moveMenu(_ selected: [ClipboardItem]) -> some View {
        let plainCollections = CollectionTargets.accepting(collections)
        return Menu {
            ForEach(plainCollections, id: \.id) { board in
                Button {
                    appState.moveToCollection(selected, collectionID: board.id)
                    library.endSelection()
                } label: {
                    Label(board.name, systemImage: board.symbolName)
                }
            }
            Divider()
            Button("Remove from Collection") {
                appState.moveToCollection(selected, collectionID: nil)
                library.endSelection()
            }
            Divider()
            Button("New Collection\u{2026}", systemImage: "plus") {
                library.beginNewCollection(with: selected.map(\.id))
                library.endSelection()
            }
            .accessibilityIdentifier(MobileAccessibilityID.newCollectionMenuItem)
        } label: {
            Image(systemName: "folder.badge.plus")
                .frame(minWidth: TouchTarget.minimum, minHeight: TouchTarget.minimum)
        }
        .disabled(library.selectedClipIDs.isEmpty)
        .accessibilityLabel(String(localized: "Move to Collection"))
    }

    /// Six colors and Remove Mark on every selected clip, as one Undo step (ADR 0089).
    private func markMenu(_ selected: [ClipboardItem]) -> some View {
        Menu {
            ForEach(ClipMark.allCases, id: \.rawValue) { mark in
                Button {
                    appState.setMark(ClipMark.choosing(mark, over: selected.map(\.mark)), on: selected)
                    library.endSelection()
                } label: {
                    Label {
                        Text(mark.name ?? mark.rawValue)
                    } icon: {
                        Image(uiImage: MarkMenu.dot(mark, isCurrent: false))
                    }
                }
            }
            Divider()
            Button("Remove Mark") {
                appState.setMark(nil, on: selected)
                library.endSelection()
            }
        } label: {
            Image(systemName: "circle.fill")
                .frame(minWidth: TouchTarget.minimum, minHeight: TouchTarget.minimum)
        }
        .disabled(library.selectedClipIDs.isEmpty)
        .accessibilityLabel(String(localized: "Mark"))
        .accessibilityIdentifier(MobileAccessibilityID.markSelectedMenu)
    }

    /// Mark as Sensitive on the selected pictures and links; hidden clips are left out and the person is told.
    @ViewBuilder
    private func sensitiveButton(_ selected: [ClipboardItem]) -> some View {
        let plan = ShelfBulk.sensitivityPlan(
            selected.map {
                ShelfBulk.SensitivityCandidate(
                    id: $0.id, type: $0.type, isNSFW: $0.isCoveredByContentFilter(in: .current()),
                    isHiddenSecret: $0.sensitivityRaw != nil,
                    isCovered: appState.secretReveal.isCoveredForPrivacy($0.id),
                    isConcealed: appState.secretReveal.concealment(for: $0).isConcealed
                )
            },
            platform: .iOS
        )
        if !plan.targets.isEmpty {
            Button {
                appState.setSensitive(selected.filter { plan.targets.contains($0.id) }, to: plan.makeSensitive)
                if plan.skipped > 0 {
                    appState
                        .tell(
                            String(
                                localized: "\(CountText.clips(plan.skipped)) left out. Hidden ones are separate."
                            )
                        )
                }
                library.endSelection()
            } label: {
                Image(systemName: plan.makeSensitive ? "eye.slash" : "eye")
                    .frame(minWidth: TouchTarget.minimum, minHeight: TouchTarget.minimum)
            }
            .accessibilityLabel(String(localized: plan.makeSensitive ? "Mark as Sensitive" : "Mark as Not Sensitive"))
            .accessibilityIdentifier(MobileAccessibilityID.sensitiveSelectedButton)
        }
    }

    private func deleteSelected() {
        let ids = Array(library.selectedClipIDs)
        library.endSelection()
        Task { await appState.delete(ids) }
    }
}
