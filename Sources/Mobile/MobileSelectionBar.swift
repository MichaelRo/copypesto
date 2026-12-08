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
        let actions = actionButtons(selected: selected, textual: textual, anyUnpinned: anyUnpinned)

        ViewThatFits(in: .horizontal) {
            HStack(spacing: 0) { actions }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) { actions }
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
                    .frame(minWidth: TouchTarget.minimum, maxWidth: .infinity, minHeight: TouchTarget.minimum)
            }
            .accessibilityLabel(String(localized: "Copy All"))
            .accessibilityIdentifier(MobileAccessibilityID.copyAllButton)
        }

        moveMenu(selected)

        markMenu(selected)
        privacyMenu(selected)

        Button {
            let ids = selected.map(\.id)
            let pin = anyUnpinned
            Task {
                await appState.setPinned(ids, pinned: pin)
                library.endSelection()
            }
        } label: {
            Image(systemName: anyUnpinned ? "pin" : "pin.slash")
                .frame(minWidth: TouchTarget.minimum, maxWidth: .infinity, minHeight: TouchTarget.minimum)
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
                .frame(minWidth: TouchTarget.minimum, maxWidth: .infinity, minHeight: TouchTarget.minimum)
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
                .frame(minWidth: TouchTarget.minimum, maxWidth: .infinity, minHeight: TouchTarget.minimum)
        }
        .disabled(library.selectedClipIDs.isEmpty)
        .accessibilityLabel(String(localized: "Move to Collection"))
    }

    /// Every mark color and Remove Mark on every selected clip, as one Undo step (ADRs 0089, 0095).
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
            Button("Remove Color") {
                appState.setMark(nil, on: selected)
                library.endSelection()
            }
        } label: {
            Image(systemName: "circle.fill")
                .frame(minWidth: TouchTarget.minimum, maxWidth: .infinity, minHeight: TouchTarget.minimum)
        }
        .disabled(library.selectedClipIDs.isEmpty)
        .accessibilityLabel(String(localized: "Color"))
        .accessibilityIdentifier(MobileAccessibilityID.markSelectedMenu)
    }

    /// The card menu's Privacy, for the whole selection: Mark as Sensitive on what can be marked (hidden clips are left
    /// out and the person is told) and Treat as Secret on the unmasked texts. Not a Secret stays one clip at a time,
    /// behind Touch ID (ADR 0090).
    @ViewBuilder
    private func privacyMenu(_ selected: [ClipboardItem]) -> some View {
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
        let secrets = ShelfBulk.treatAsSecretTargets(selected.map {
            ShelfBulk.SecretCandidate(
                id: $0.id, type: $0.type, sensitivityRaw: $0.sensitivityRaw, analysisPending: $0.analysisPending
            )
        })
        if !plan.targets.isEmpty || !secrets.isEmpty {
            Menu {
                if !plan.targets.isEmpty {
                    Button(
                        plan.makeSensitive ? "Mark as Sensitive" : "Mark as Not Sensitive",
                        systemImage: plan.makeSensitive ? "eye.slash" : "eye"
                    ) {
                        appState.setSensitive(selected.filter { plan.targets.contains($0.id) }, to: plan.makeSensitive)
                        if plan.skipped > 0 {
                            appState.tell(
                                String(
                                    localized: "\(CountText.clips(plan.skipped)) left out. Hidden ones are separate."
                                )
                            )
                        }
                        library.endSelection()
                    }
                }
                if !secrets.isEmpty {
                    Button("Treat as Secret", systemImage: "lock") {
                        library.endSelection()
                        Task { await appState.treatAsSecret(ids: secrets) }
                    }
                }
            } label: {
                Image(systemName: "hand.raised")
                    .frame(minWidth: TouchTarget.minimum, maxWidth: .infinity, minHeight: TouchTarget.minimum)
            }
            .accessibilityLabel(String(localized: "Privacy"))
            .accessibilityIdentifier(MobileAccessibilityID.privacySelectedMenu)
        }
    }

    private func deleteSelected() {
        let ids = Array(library.selectedClipIDs)
        library.endSelection()
        Task { await appState.delete(ids) }
    }
}
