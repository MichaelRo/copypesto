// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// Per-cell observable model owned by each pooled `LibraryGridCell` so `UICollectionView` updates cell contents in
/// place without tearing down or rebuilding `UIHostingConfiguration` (P2-1).
@MainActor
@Observable
final class LibraryCellState {
    var item: ClipboardItem?
    var width: CGFloat = 0
    var height: CGFloat?
    var isFocused = false
    var collectionBadge: CardCollectionBadge?
    var nsfwMode: NSFWMode = .blur
    var appearance: ClipCard.Appearance = .current()
    var reorder: ClipCard.ReorderContext?
    var revision: ClipCard.Revision?
    var showsReorderOverlay = false
    var isDisplayed = false

    @ObservationIgnored var lastRenderKey: LibraryCellRenderKey?

    func apply(item: ClipboardItem, key: LibraryCellRenderKey) {
        if self.item !== item { self.item = item }
        if width != key.width { width = key.width }
        if height != key.height { height = key.height }
        if isFocused != key.isFocused { isFocused = key.isFocused }
        if collectionBadge != key.collectionBadge { collectionBadge = key.collectionBadge }
        if nsfwMode != key.nsfwMode { nsfwMode = key.nsfwMode }
        if appearance != key.appearance { appearance = key.appearance }
        if reorder != key.reorder { reorder = key.reorder }
        if revision != key.revision { revision = key.revision }
        if showsReorderOverlay != key.showsReorderOverlay { showsReorderOverlay = key.showsReorderOverlay }
        lastRenderKey = key
    }

    func clear() {
        item = nil
        collectionBadge = nil
        reorder = nil
        revision = nil
        isFocused = false
        showsReorderOverlay = false
        isDisplayed = false
        lastRenderKey = nil
    }
}

/// Value fingerprint of every per-cell input so visible cells skip redundant `LibraryCellState` mutations when an
/// unrelated sibling clip or revision changes.
struct LibraryCellRenderKey: Equatable {
    let id: UUID
    let width: CGFloat
    let height: CGFloat?
    let isFocused: Bool
    let collectionBadge: CardCollectionBadge?
    let nsfwMode: NSFWMode
    let appearance: ClipCard.Appearance
    let reorder: ClipCard.ReorderContext?
    let revision: ClipCard.Revision
    let showsReorderOverlay: Bool
}

/// Shared grid-wide environment forwarded into every `UIHostingConfiguration` root cell so theme tokens, clock ticks,
/// and collections update live without recreating hosting configurations.
@MainActor
@Observable
final class LibraryCellSharedContext {
    var accent: Color
    var accentLabel: Color
    var surface: Color
    var cardFill: Color?
    var differentiateWithoutColorOverride: Bool?
    var reduceTransparencyOverride: Bool?
    var typeSize: DynamicTypeSize
    var horizontalSizeClass: UserInterfaceSizeClass?
    var minute: Date
    var collections: [Pinboard]

    @ObservationIgnored let appState: MobileAppState
    @ObservationIgnored let library: LibraryModel
    @ObservationIgnored let reorderDrop: ReorderDropState

    init(
        appState: MobileAppState,
        library: LibraryModel,
        reorderDrop: ReorderDropState,
        environment: EnvironmentSnapshot,
        minute: Date,
        collections: [Pinboard]
    ) {
        self.appState = appState
        self.library = library
        self.reorderDrop = reorderDrop
        accent = environment.accent
        accentLabel = environment.accentLabel
        surface = environment.surface
        cardFill = environment.cardFill
        differentiateWithoutColorOverride = environment.differentiateWithoutColorOverride
        reduceTransparencyOverride = environment.reduceTransparencyOverride
        typeSize = environment.typeSize
        horizontalSizeClass = environment.horizontalSizeClass
        self.minute = minute
        self.collections = collections
    }

    func sync(environment: EnvironmentSnapshot, minute: Date, collections: [Pinboard]) {
        if accent != environment.accent { accent = environment.accent }
        if accentLabel != environment.accentLabel { accentLabel = environment.accentLabel }
        if surface != environment.surface { surface = environment.surface }
        if cardFill != environment.cardFill { cardFill = environment.cardFill }
        if differentiateWithoutColorOverride != environment.differentiateWithoutColorOverride {
            differentiateWithoutColorOverride = environment.differentiateWithoutColorOverride
        }
        if reduceTransparencyOverride != environment.reduceTransparencyOverride {
            reduceTransparencyOverride = environment.reduceTransparencyOverride
        }
        if typeSize != environment.typeSize { typeSize = environment.typeSize }
        if horizontalSizeClass != environment.horizontalSizeClass {
            horizontalSizeClass = environment.horizontalSizeClass
        }
        if self.minute != minute { self.minute = minute }
        if self.collections.count != collections.count
            || !zip(self.collections, collections).allSatisfy({ $0 === $1 })
        {
            self.collections = collections
        }
    }

    struct EnvironmentSnapshot {
        let accent: Color
        let accentLabel: Color
        let surface: Color
        let cardFill: Color?
        let differentiateWithoutColorOverride: Bool?
        let reduceTransparencyOverride: Bool?
        let typeSize: DynamicTypeSize
        let horizontalSizeClass: UserInterfaceSizeClass?
    }
}

/// SwiftUI view hosted once per recycled `LibraryGridCell` via `UIHostingConfiguration`.
/// Keying `SelectionAwareCard` on `item.id` resets `@State var media` cleanly on cell reuse for a different clip while
/// preserving decoded media across in-place updates (pin, select, focus) to the same clip.
struct LibraryCardCellRoot: View {
    let cellState: LibraryCellState
    let shared: LibraryCellSharedContext

    var body: some View {
        Group {
            if let item = cellState.item, !item.isDeleted, let revision = cellState.revision {
                SelectionAwareCard(
                    item: item,
                    width: cellState.width,
                    height: cellState.height,
                    collections: shared.collections,
                    isFocused: cellState.isFocused,
                    collectionBadge: cellState.collectionBadge,
                    nsfwMode: cellState.nsfwMode,
                    appearance: cellState.appearance,
                    reorder: cellState.reorder,
                    isDisplayed: cellState.isDisplayed,
                    revision: revision
                )
                .overlay {
                    if cellState.showsReorderOverlay {
                        CardInsertionBarOverlay(state: shared.reorderDrop, itemID: item.id)
                    }
                }
                .id(item.id)
            } else {
                Color.clear
            }
        }
        .environment(shared.appState)
        .environment(shared.library)
        .environment(\.pestoAccent, shared.accent)
        .environment(\.pestoAccentLabel, shared.accentLabel)
        .environment(\.pestoSurface, shared.surface)
        .environment(\.pestoCardFill, shared.cardFill)
        .environment(\.differentiateWithoutColorOverride, shared.differentiateWithoutColorOverride)
        .environment(\.reduceTransparencyOverride, shared.reduceTransparencyOverride)
        .environment(\.dynamicTypeSize, shared.typeSize)
        .environment(\.horizontalSizeClass, shared.horizontalSizeClass)
        .environment(\.cardClock, shared.minute)
        .environment(\.peerDeviceNames, shared.appState.peerDeviceNames)
        .environment(\.sourceAppCatalog, shared.appState.sourceApps)
        .defaultAppStorage(AppDefaults.store)
    }
}
