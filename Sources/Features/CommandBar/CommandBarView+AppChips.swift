// SPDX-License-Identifier: MIT
import PestoCore
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

extension CommandBarView {
    var appChips: [SourceApp] {
        AppChipsRow.chips(
            recent: suggestionsModel.suggestions.recentApps,
            frontmost: suggestionsModel.frontmost,
            allApps: suggestionsModel.suggestions.allApps,
            pinnedBundleIDs: AppChips.pinnedIDs(from: pinnedAppChipsRaw)
        )
    }

    static let allChipID = AnyHashable("all-collections")
    static let pinnedChipID = AnyHashable("pinned-clips")
    static let creatorID = AnyHashable("new-collection-creator")
    static let scopeViewportAnchorKey = "__searchScopeViewport__"
    /// A point added to the measured width of the collection chips: a fractional width rounded down would clip the last
    /// chip's edge and make the row scroll for nothing.
    static let scrollSlack: CGFloat = 1

    var allCollectionChip: some View {
        CollectionChip(
            name: "All",
            symbolName: "tray.full",
            color: .primary,
            isSelected: appState.selectedCollectionID == nil && !appState.showPinnedOnly,
            isDropTargeted: isAllDropTarget && appState.isDragging && appState.draggingItemID != nil,
            spokenName: "All collections"
        ) {
            appState.selectedCollectionID = nil
            appState.showPinnedOnly = false
        }
        .id(Self.allChipID)
        .onDrop(
            of: [UTType(exportedAs: DragTypes.clipIDType)],
            delegate: ClipOnlyDropDelegate(appState: appState, isTargeted: $isAllDropTarget) {
                let ids = appState.draggingItemIDs
                guard !ids.isEmpty else { return false }
                defer {
                    appState.draggingItemIDs = []
                    if appState.draggingPinboardID == nil { appState.isDragging = false }
                }
                guard !appState.isHistoryLockedNow() else { return false }
                moveItems(ids: ids, toCollectionID: nil)
                return true
            }
        )
        .contextMenu {
            Button("New Clip\u{2026}") { appState.openNewClip?(nil) }
            Button("New Snippet\u{2026}") { appState.openNewSnippet?() }
        }
    }

    var showsPinnedChip: Bool {
        if appState.showPinnedOnly { return true }
        guard let store = appState.historyStore else { return false }
        _ = store.structuralRevision
        let hidesNSFW = skipSensitiveMedia || nsfwModeRaw == NSFWMode.hide.rawValue
        return store.hasPinned(hidesSensitive: hidesNSFW, collectionLock: appState.collectionLock)
    }

    var pinnedCollectionChip: some View {
        CollectionChip(
            name: String(localized: "Pinned"),
            symbolName: "pin",
            color: .primary,
            isSelected: appState.showPinnedOnly,
            isDropTargeted: isPinnedDropTarget && appState.isDragging && appState.draggingItemID != nil,
            spokenName: String(localized: "Pinned clips")
        ) {
            appState.showPinnedOnly = true
        }
        .id(Self.pinnedChipID)
        .onDrop(
            of: [UTType(exportedAs: DragTypes.clipIDType)],
            delegate: ClipOnlyDropDelegate(appState: appState, isTargeted: $isPinnedDropTarget) {
                appState.pinDroppedClip(in: modelContext)
            }
        )
        .transition(.scale(scale: 0.85).combined(with: .opacity))
    }

    func scrollToSelection(_ proxy: ScrollViewProxy) {
        if appState.showPinnedOnly {
            scroll(to: Self.pinnedChipID, in: proxy, anchor: .center)
            return
        }
        let id = appState.selectedCollectionID
        guard id == nil || pinboards.contains(where: { $0.id == id }) else { return }
        scroll(to: id.map { AnyHashable($0) } ?? Self.allChipID, in: proxy, anchor: .center)
    }

    func scroll(to id: AnyHashable, in proxy: ScrollViewProxy, anchor: UnitPoint) {
        withAnimation(Motion.animation(.pestoMove)) { proxy.scrollTo(id, anchor: anchor) }
    }

    /// Outside the scroll view, right after it, so the apps stay in reach however many collections push the row past
    /// the bar.
    var pinnedAppChips: some View {
        HStack(spacing: 6) {
            Divider()
                .frame(height: 14)
                .padding(.horizontal, 2)
            AppChipsRow(
                recent: suggestionsModel.suggestions.recentApps, frontmost: suggestionsModel.frontmost,
                allApps: suggestionsModel.suggestions.allApps,
                collapsesLabels: !pinboards.isEmpty,
                hoverModel: appChipHover
            )
        }
        .fixedSize(horizontal: true, vertical: false)
        .padding(.leading, 6)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("App filters")
    }

    var chipsRow: some View {
        HStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    scrollableChips
                        // Room for focus ring, drop-target lift, and trailing reorder bar; taken back below.
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .onGeometryChange(for: CGFloat.self, of: \.size.width) { width in
                                // The first measurement is placed as is; later ones (the creator opening) glide.
                                if chipsContentWidth == nil {
                                    chipsContentWidth = width
                                } else {
                                    withAnimation(Motion.animation(.pestoMove)) { chipsContentWidth = width }
                                }
                            }
                }
                .layoutPriority(1)
                // Hugs its chips so the app chips sit right after the last collection, and only scrolls (with the app
                // chips held at the bar's end) once the collections run past the room there is.
                .frame(maxWidth: chipsContentWidth.map { $0 + Self.scrollSlack } ?? .infinity, alignment: .leading)
                .padding(.horizontal, -6)
                .padding(.vertical, -3)
                .accessibilityLabel("Collections")
                .onChange(of: appState.selectedCollectionID) { scrollToSelection(proxy) }
                .onChange(of: appState.showPinnedOnly) { scrollToSelection(proxy) }
                // A new collection is selected before the query has its chip, so look again once it has arrived.
                .onChange(of: pinboards.map(\.id)) { scrollToSelection(proxy) }
                .onChange(of: appState.isCreatingCollection) { _, creating in
                    if creating { scroll(to: Self.creatorID, in: proxy, anchor: .trailing) }
                }
            }
            if !appChips.isEmpty {
                pinnedAppChips
            }
            Spacer(minLength: 0)
            rightToolbar
        }
    }

    func moveItems(ids: [UUID], toCollectionID collectionID: UUID?) {
        guard !ids.isEmpty, !appState.isHistoryLockedNow() else { return }
        if let collectionID, pinboards.first(where: { $0.id == collectionID }).map(CollectionTargets.accepts) != true {
            return
        }
        let fetched = (try? modelContext.fetch(FetchDescriptor<ClipboardItem>(
            predicate: #Predicate { ids.contains($0.id) }
        ))) ?? []
        let byID = Dictionary(fetched.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let targetIsLocked = collectionID.map { LockedCollections.current().contains($0) } ?? false
        let admitScope: UUID? = targetIsLocked ? appState.selectedCollectionID : nil
        let moving = ids.compactMap { byID[$0] }.filter { item in
            item.collectionID != collectionID
                && appState.collectionLock.admits(collectionID: item.collectionID, in: admitScope)
        }
        guard !moving.isEmpty else { return }
        let orderByID: [UUID: Int?] = if let collectionID {
            Dictionary(
                uniqueKeysWithValues: zip(
                    moving.map(\.id),
                    CollectionOrder.ordersForNewlyAdded(
                        count: moving.count, into: collectionID, in: modelContext, excluding: Set(moving.map(\.id))
                    )
                )
            )
        } else {
            [:]
        }
        appState.clipEditor(context: modelContext).edit(moving) { clip in
            clip.collectionID = collectionID
            clip.collectionOrder = orderByID[clip.id].flatMap(\.self)
        }
        if targetIsLocked {
            for item in moving {
                ThumbnailService.invalidate(id: item.id)
            }
        }
    }
}

struct SearchButtonStyle: ViewModifier {
    func body(content: Content) -> some View {
        content.buttonStyle(ShelfBarButtonStyle())
    }
}
