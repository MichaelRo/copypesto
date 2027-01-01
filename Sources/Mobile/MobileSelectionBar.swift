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

    /// Resolves all selected clips across scopes (D2): currently visible clips come first in grid order, followed by
    /// selected clips from other scopes ordered newest-first.
    static func orderedSelection(
        ids: Set<UUID>,
        in store: HistoryStore?,
        indexByID: [UUID: Int]
    )
    -> [ClipboardItem] {
        guard let store, !ids.isEmpty else { return [] }
        let items = ids.compactMap { store.item(for: $0) }.filter { !$0.isDeleted }
        return items.sorted { lhs, rhs in
            let leftRank = indexByID[lhs.id]
            let rightRank = indexByID[rhs.id]
            switch (leftRank, rightRank) {
            case let (left?, right?): return left < right
            case (_?, nil): return true
            case (nil, _?): return false
            case (nil, nil): return lhs.timestamp > rhs.timestamp
            }
        }
    }

    private func orderedSelectedItems(in store: HistoryStore?) -> [ClipboardItem] {
        Self.orderedSelection(ids: library.selectedClipIDs, in: store, indexByID: listing.indexByID)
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
        let hasNonTextual = selected.contains { $0.type != .text && $0.type != .code }
        let canCopyJoined = textual.count >= 2 && !hasNonTextual
        if selected.count >= 2, !textual.isEmpty {
            Button {
                if canCopyJoined {
                    if appState.copyJoined(textual) {
                        library.endSelection()
                    }
                } else {
                    let notice = String(localized: "Copy All joins text clips only.")
                    appState.tell(notice)
                    Announcer.announce(notice)
                }
            } label: {
                Image(systemName: "doc.on.doc")
                    .frame(minWidth: TouchTarget.minimum, maxWidth: .infinity, minHeight: TouchTarget.minimum)
                    .opacity(canCopyJoined ? 1 : 0.4)
            }
            .accessibilityLabel(String(localized: "Copy All"))
            .accessibilityHint(
                canCopyJoined
                    ? Text("Copies the selected text clips together.")
                    : Text("Unavailable while non-text clips are selected.")
            )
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
                    if CollectionSymbol.isEmoji(board.symbolName) {
                        Text("\(board.symbolName) \(board.name)")
                    } else {
                        Label(board.name, systemImage: board.symbolName)
                    }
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

    /// Every mark color and Remove Mark on every selected clip, as one Undo step (ADR 0015).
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

    private func revealPlan(for selected: [ClipboardItem], mode: NSFWMode) -> ShelfBulk.RevealPlan {
        ShelfBulk.revealPlan(selected.map {
            ShelfBulk.RevealCandidate(
                id: $0.id,
                isSecret: $0.sensitivityRaw != nil,
                isSensitive: $0.isCoveredByContentFilter(in: mode),
                isCoveredByPrivacy: appState.secretReveal.isContentCovered,
                isCoverShown: !appState.secretReveal.isCoveredForPrivacy($0.id),
                isSecretShown: appState.secretReveal.isShown($0),
                isSensitiveShown: appState.secretReveal.isNSFWShown($0.id),
                canAuthenticate: appState.secretReveal.canAuthenticate,
                isPending: $0.analysisPending
            )
        })
    }

    /// The card menu's Privacy, for the whole selection: Show / Hide hidden clips (authenticating once when secrets
    /// are included, ADR 0003), Mark as Sensitive on what can be marked (hidden clips are left out and the person is
    /// told) and Treat as Secret on the unmasked texts. Not a Secret stays one clip at a time, behind Face ID.
    private func sensitivityPlan(for selected: [ClipboardItem], mode: NSFWMode) -> ShelfBulk.SensitivityPlan {
        ShelfBulk.sensitivityPlan(
            selected.map {
                ShelfBulk.SensitivityCandidate(
                    id: $0.id, type: $0.type, isNSFW: $0.isCoveredByContentFilter(in: mode),
                    isHiddenSecret: $0.sensitivityRaw != nil,
                    isCovered: appState.secretReveal.isCoveredForPrivacy($0.id),
                    isConcealed: appState.secretReveal.concealment(for: $0).isConcealed,
                    isPending: $0.analysisPending
                )
            },
            platform: .iOS
        )
    }

    @ViewBuilder
    private func privacyMenu(_ selected: [ClipboardItem]) -> some View {
        let mode = NSFWMode.current()
        let visibleSelected = selected.filter { listing.indexByID[$0.id] != nil }
        let reveal = revealPlan(for: visibleSelected, mode: mode)
        let plan = sensitivityPlan(for: selected, mode: mode)
        let secrets = ShelfBulk.treatAsSecretTargets(selected.map {
            ShelfBulk.SecretCandidate(
                id: $0.id, type: $0.type, sensitivityRaw: $0.sensitivityRaw, analysisPending: $0.analysisPending
            )
        })
        if !reveal.isEmpty || !plan.targets.isEmpty || !secrets.isEmpty {
            Menu {
                if !reveal.isEmpty {
                    Button(
                        reveal.willShow ? "Show" : "Hide Again",
                        systemImage: reveal.willShow ? "eye" : "eye.slash"
                    ) {
                        applyReveal()
                    }
                    if !plan.targets.isEmpty || !secrets.isEmpty {
                        Divider()
                    }
                }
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

    private func applyReveal() {
        let selected = orderedSelectedItems(in: appState.historyStore).filter { listing.indexByID[$0.id] != nil }
        let plan = revealPlan(for: selected, mode: .current())
        guard !appState.isHistoryLockedNow(), !plan.isEmpty else { return }
        if !plan.willShow {
            appState.secretReveal.hide(plan.secretTargets)
            appState.secretReveal.hideNSFW(plan.sensitiveTargets)
            appState.secretReveal.hideUnderCover(plan.coverTargets)
            Announcer.announce(String(localized: "Hidden"))
            return
        }
        guard plan.needsAuthentication else {
            appState.secretReveal.showUnderCover(plan.coverTargets)
            appState.secretReveal.showNSFW(plan.sensitiveTargets)
            Announcer.announce(
                !plan.coverTargets.isEmpty && plan.sensitiveTargets.isEmpty
                    ? String(localized: "Privacy cover lifted")
                    : String(localized: "Shown")
            )
            return
        }
        Task {
            let reason = String(localized: "Show hidden clips")
            let allowedSecrets = plan.secretTargets.filter { listing.indexByID[$0] != nil }
            let targets = Set(allowedSecrets)
            let shownAs = Dictionary(
                selected.filter { targets.contains($0.id) }.map { ($0.id, $0.contentHash) },
                uniquingKeysWith: { first, _ in first }
            )
            let shown = await appState.secretReveal.show(shownAs, reason: reason) {
                guard !appState.isHistoryLockedNow(), appState.isActivated else { return false }
                let stillVisible = allowedSecrets.allSatisfy { listing.indexByID[$0] != nil }
                guard stillVisible else { return false }
                if appState.secretReveal.isContentCovered {
                    return allowedSecrets.allSatisfy { !appState.secretReveal.isCoveredForPrivacy($0) }
                }
                return true
            }
            if shown {
                let allowedSensitive = plan.sensitiveTargets.filter { id in
                    listing.indexByID[id] != nil
                        && (!appState.secretReveal.isContentCovered || !appState.secretReveal.isCoveredForPrivacy(id))
                }
                appState.secretReveal.showNSFW(allowedSensitive)
                Announcer.announce(String(localized: "Shown"))
            }
        }
    }

    private func deleteSelected() {
        let ids = Array(library.selectedClipIDs)
        library.endSelection()
        Task { await appState.delete(ids) }
    }
}
