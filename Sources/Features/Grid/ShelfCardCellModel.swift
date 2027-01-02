// SPDX-License-Identifier: MIT
import AppKit
import Observation
import PestoCore
import SwiftData
import SwiftUI

/// Shelf-wide context shared across all ~14–18 pooled `ShelfCollectionItem` cells so each cell's `SafeHostingView`
/// stays alive across 5,000+ clips without tearing down or rebuilding its environment tree.
@MainActor
@Observable
final class ShelfCardSharedContext {
    var showRequest: ShowRequest?
    var hideSecretsGeneration = 0
    var unavailableHotkeySlots: Set<Int> = []
    var previewsAllowed = true
    var canRevealHidden = true
    var inCollection = false
    var cardDimensions: CGSize = CardSize.dimensions(sizeRaw: Setting.cardSize.defaultValue, customWidth: 0)
    var isLight = false
    var rowContext: GridView.CardRowContext
    var displayedCount = 0
    var layoutDirection: LayoutDirection = .leftToRight
    var differentiateWithoutColorOverride: Bool?
    var reduceTransparencyOverride: Bool?
    /// Observed so toggling Floating Window auto-paste (`copyOnly`/`pasteImmediately`) refreshes every cell's
    /// injected `CardActions` environment cleanly.
    var copyOnly = false
    var pasteImmediately = false

    /// Rebuilt each `GridView` update without triggering `@Observable` fan-out across untouched cells.
    @ObservationIgnored var cardActions: CardActions
    @ObservationIgnored var clipEditor: ClipEditor
    @ObservationIgnored var appState: AppState
    @ObservationIgnored var shelfActions: ShelfActionDispatcher
    @ObservationIgnored var modelContext: ModelContext
    @ObservationIgnored var focusState: ShelfFocusState
    @ObservationIgnored var focusAnchor: CardMenuAnchor
    @ObservationIgnored var scrollState: ShelfScrollState
    @ObservationIgnored var cardInsertion: CardInsertionModel
    @ObservationIgnored var dragCoordinator: CardDragCoordinator
    @ObservationIgnored var onReorderItem: (UUID, UUID, CollectionReorder.Side) -> Void
    @ObservationIgnored var onReorderAccessibilityMove: (UUID, Int) -> Void

    init(
        appState: AppState,
        shelfActions: ShelfActionDispatcher,
        modelContext: ModelContext,
        focusState: ShelfFocusState,
        focusAnchor: CardMenuAnchor,
        scrollState: ShelfScrollState,
        cardInsertion: CardInsertionModel,
        dragCoordinator: CardDragCoordinator,
        cardActions: CardActions,
        clipEditor: ClipEditor,
        rowContext: GridView.CardRowContext,
        onReorderItem: @escaping (UUID, UUID, CollectionReorder.Side) -> Void,
        onReorderAccessibilityMove: @escaping (UUID, Int) -> Void
    ) {
        self.appState = appState
        self.shelfActions = shelfActions
        self.modelContext = modelContext
        self.focusState = focusState
        self.focusAnchor = focusAnchor
        self.scrollState = scrollState
        self.cardInsertion = cardInsertion
        self.dragCoordinator = dragCoordinator
        self.cardActions = cardActions
        self.clipEditor = clipEditor
        self.rowContext = rowContext
        self.onReorderItem = onReorderItem
        self.onReorderAccessibilityMove = onReorderAccessibilityMove
    }

    /// Reads the Floating Window mode flags so SwiftUI refreshes `.environment(\.cardActions)` when toggled.
    var activeCardActions: CardActions {
        _ = (copyOnly, pasteImmediately)
        return cardActions
    }

    func clearClosures() {
        cardActions = CardActions()
        onReorderItem = { _, _, _ in }
        onReorderAccessibilityMove = { _, _ in }
    }
}

/// Non-observable reference box stored in `GridView`'s `@State` so `ShelfCardSharedContext` is created once per grid
/// lifetime and updated in `ShelfCollectionView.updateNSView` (never mutating `@Observable` during `GridView.body`).
@MainActor
final class ShelfCardSharedHolder {
    var context: ShelfCardSharedContext?
}

extension ShelfCardSharedContext {
    struct SyncValues {
        let appState: AppState
        let shelfActions: ShelfActionDispatcher
        let modelContext: ModelContext
        let cardActions: CardActions
        let clipEditor: ClipEditor
        let showRequest: ShowRequest?
        let hideSecretsGeneration: Int
        let unavailableHotkeySlots: Set<Int>
        let previewsAllowed: Bool
        let canRevealHidden: Bool
        let inCollection: Bool
        let cardDimensions: CGSize
        let isLight: Bool
        let rowContext: GridView.CardRowContext
        let displayedCount: Int
        let layoutDirection: LayoutDirection
        let differentiateWithoutColorOverride: Bool?
        let reduceTransparencyOverride: Bool?
        let copyOnly: Bool
        let pasteImmediately: Bool
        let onReorderItem: (UUID, UUID, CollectionReorder.Side) -> Void
        let onReorderAccessibilityMove: (UUID, Int) -> Void

        func visualRevision(
            mediaRevision: Int,
            filterEditGeneration: Int,
            storeRevision: Int,
            selectedCollectionID: UUID?
        )
        -> Int {
            var hasher = Hasher()
            hasher.combine(mediaRevision)
            hasher.combine(filterEditGeneration)
            hasher.combine(storeRevision)
            hasher.combine(isLight)
            hasher.combine(hideSecretsGeneration)
            hasher.combine(showRequest?.token)
            hasher.combine(unavailableHotkeySlots)
            hasher.combine(canRevealHidden)
            hasher.combine(selectedCollectionID)
            hasher.combine(rowContext.showsFirstCopyTime)
            hasher.combine(rowContext.isBlurred)
            hasher.combine(rowContext.detailSuppressed)
            hasher.combine(rowContext.cardSettings.cardSizeRaw)
            hasher.combine(rowContext.cardSettings.cardWidth)
            hasher.combine(rowContext.cardSettings.nsfwModeRaw)
            hasher.combine(rowContext.cardSettings.linkPreviews)
            hasher.combine(rowContext.acceptsReorderDrop)
            hasher.combine(rowContext.collections.count)
            for col in rowContext.collections {
                hasher.combine(col.id)
                hasher.combine(col.name)
                hasher.combine(col.symbolName)
            }
            hasher.combine(displayedCount)
            hasher.combine(layoutDirection == .rightToLeft)
            hasher.combine(differentiateWithoutColorOverride)
            hasher.combine(reduceTransparencyOverride)
            hasher.combine(copyOnly)
            hasher.combine(pasteImmediately)
            return hasher.finalize()
        }
    }

    func sync(_ values: SyncValues) {
        appState = values.appState
        shelfActions = values.shelfActions
        modelContext = values.modelContext
        cardActions = values.cardActions
        clipEditor = values.clipEditor
        onReorderItem = values.onReorderItem
        onReorderAccessibilityMove = values.onReorderAccessibilityMove
        assignIfChanged(\.showRequest, values.showRequest) { $0?.token == $1?.token }
        assignIfChanged(\.hideSecretsGeneration, values.hideSecretsGeneration)
        assignIfChanged(\.unavailableHotkeySlots, values.unavailableHotkeySlots)
        assignIfChanged(\.previewsAllowed, values.previewsAllowed)
        assignIfChanged(\.canRevealHidden, values.canRevealHidden)
        assignIfChanged(\.inCollection, values.inCollection)
        assignIfChanged(\.cardDimensions, values.cardDimensions)
        assignIfChanged(\.isLight, values.isLight)
        assignIfChanged(\.rowContext, values.rowContext)
        assignIfChanged(\.displayedCount, values.displayedCount)
        assignIfChanged(\.layoutDirection, values.layoutDirection)
        assignIfChanged(\.differentiateWithoutColorOverride, values.differentiateWithoutColorOverride)
        assignIfChanged(\.reduceTransparencyOverride, values.reduceTransparencyOverride)
        assignIfChanged(\.copyOnly, values.copyOnly)
        assignIfChanged(\.pasteImmediately, values.pasteImmediately)
    }

    private func assignIfChanged<Value: Equatable>(
        _ keyPath: ReferenceWritableKeyPath<ShelfCardSharedContext, Value>,
        _ newValue: Value
    ) {
        if self[keyPath: keyPath] != newValue { self[keyPath: keyPath] = newValue }
    }

    private func assignIfChanged<Value>(
        _ keyPath: ReferenceWritableKeyPath<ShelfCardSharedContext, Value>,
        _ newValue: Value,
        equals: (Value, Value) -> Bool
    ) {
        if !equals(self[keyPath: keyPath], newValue) { self[keyPath: keyPath] = newValue }
    }
}

/// Per-cell observable model swapped in place when `NSCollectionView` recycles a pooled `ShelfCollectionItem`.
/// Only mutations whose value actually changed are written so untouched cells skip SwiftUI body invalidation.
@MainActor
@Observable
final class ShelfCardCellModel {
    struct Configuration {
        let item: ClipboardItem
        let index: Int
        let pickNumber: Int?
        let hasSelection: Bool
        let isFlashing: Bool
        let isSuggested: Bool
        let revealedFromOutside: Bool
        let secretRevealedFromOutside: Bool
        var drawnStateHash: Int = 0
    }

    let shared: ShelfCardSharedContext
    var item: ClipboardItem?
    var index = 0
    var pickNumber: Int?
    var hasSelection = false
    var isFlashing = false
    var isSuggested = false
    var revealedFromOutside = false
    var secretRevealedFromOutside = false
    var drawnStateHash = 0

    init(shared: ShelfCardSharedContext) {
        self.shared = shared
    }

    static func cellDrawnHash(of item: ClipboardItem) -> Int {
        var hasher = Hasher()
        hasher.combine(TextArrival.drawnHash(of: item))
        hasher.combine(item.isAlwaysCovered)
        hasher.combine(item.analysisPending)
        hasher.combine(item.byteSize)
        hasher.combine(item.previewNonce)
        return hasher.finalize()
    }

    func apply(_ config: Configuration) {
        if item?.id != config.item.id || item !== config.item { item = config.item }
        if index != config.index { index = config.index }
        if pickNumber != config.pickNumber { pickNumber = config.pickNumber }
        if hasSelection != config.hasSelection { hasSelection = config.hasSelection }
        if isFlashing != config.isFlashing { isFlashing = config.isFlashing }
        if isSuggested != config.isSuggested { isSuggested = config.isSuggested }
        if revealedFromOutside != config.revealedFromOutside { revealedFromOutside = config.revealedFromOutside }
        if secretRevealedFromOutside != config.secretRevealedFromOutside {
            secretRevealedFromOutside = config.secretRevealedFromOutside
        }
        if drawnStateHash != config.drawnStateHash { drawnStateHash = config.drawnStateHash }
    }

    /// Clears the clip reference when the cell leaves the viewport, locks, or hides, ensuring immediate `onDisappear`
    /// teardown of secrets, hover listeners, drag/menu providers, and thumbnail bitmaps (ADR 0003).
    func clear() {
        if item != nil { item = nil }
        if pickNumber != nil { pickNumber = nil }
        if isFlashing { isFlashing = false }
        if isSuggested { isSuggested = false }
        if revealedFromOutside { revealedFromOutside = false }
        if secretRevealedFromOutside { secretRevealedFromOutside = false }
        if drawnStateHash != 0 { drawnStateHash = 0 }
    }
}

/// Root SwiftUI view hosted once inside each pooled `ShelfCollectionItem`'s `SafeHostingView(pesto:)`.
struct ShelfCardCellRoot: View {
    let model: ShelfCardCellModel

    var body: some View {
        let shared = model.shared
        let dims = shared.cardDimensions
        Group {
            if let item = model.item {
                FocusBoundCard(
                    focusState: shared.focusState,
                    index: model.index,
                    itemID: item.id
                ) { isFocused, revealsDetail in
                    if shared.isLight {
                        LightCard(item: item, isFocused: isFocused)
                    } else {
                        fullCard(for: item, isFocused: isFocused, revealsDetail: revealsDetail, shared: shared)
                    }
                }
                // Keying by `item.id` inside a fixed ~16-cell `NSCollectionView` pool guarantees zero `@State`
                // leakage (`revealedSecret`, `isNSFWRevealed`, thumbnails, popovers) when a cell recycles from
                // Clip A to Clip B while keeping total AttributeGraph size strictly O(visible cells) (ADR 0003, P2-2).
                .id(item.id)
            } else {
                Color.clear
                    .frame(width: dims.width, height: dims.height)
                    .accessibilityHidden(true)
            }
        }
        .frame(width: dims.width, height: dims.height + ShelfHeight.liftRoom, alignment: .center)
        .shelfSurfaceEnvironment()
        .environment(shared.appState)
        .environment(\.shelfActions, shared.shelfActions)
        .environment(\.modelContext, shared.modelContext)
        .environment(\.cardActions, shared.activeCardActions)
        .environment(\.clipEditor, shared.clipEditor)
        .environment(\.cardDragCoordinator, shared.dragCoordinator)
        .environment(\.layoutDirection, shared.layoutDirection)
        .environment(\.differentiateWithoutColorOverride, shared.differentiateWithoutColorOverride)
        .environment(\.reduceTransparencyOverride, shared.reduceTransparencyOverride)
    }

    private func fullCard(
        for item: ClipboardItem,
        isFocused: Bool,
        revealsDetail: Bool,
        shared: ShelfCardSharedContext
    )
    -> some View {
        let drawnHash = model.drawnStateHash != 0 ? model.drawnStateHash : ShelfCardCellModel.cellDrawnHash(of: item)
        return Self.cardView(
            item: item,
            index: model.index,
            isFocused: isFocused,
            revealsDetail: revealsDetail,
            pickNumber: model.pickNumber,
            hasSelection: model.hasSelection,
            isFlashing: model.isFlashing,
            isSuggested: model.isSuggested,
            revealedFromOutside: model.revealedFromOutside,
            secretRevealedFromOutside: model.secretRevealedFromOutside,
            drawnHash: drawnHash,
            rowContext: shared.rowContext,
            appState: shared.appState,
            focusAnchor: shared.focusAnchor,
            scrollState: shared.scrollState,
            cardInsertion: shared.cardInsertion,
            showRequest: shared.showRequest,
            unavailableHotkeySlots: shared.unavailableHotkeySlots,
            previewsAllowed: shared.previewsAllowed,
            hideSecretsGeneration: shared.hideSecretsGeneration,
            canRevealHidden: shared.canRevealHidden,
            inCollection: shared.inCollection,
            displayedCount: shared.displayedCount,
            cardDimensions: shared.cardDimensions,
            onReorderItem: shared.onReorderItem,
            onReorderAccessibilityMove: shared.onReorderAccessibilityMove
        )
    }

    // swiftlint:disable:next function_parameter_count
    static func cardView(
        item: ClipboardItem,
        index idx: Int,
        isFocused: Bool,
        revealsDetail: Bool,
        pickNumber: Int?,
        hasSelection: Bool,
        isFlashing: Bool,
        isSuggested: Bool,
        revealedFromOutside: Bool,
        secretRevealedFromOutside: Bool,
        drawnHash: Int,
        rowContext context: GridView.CardRowContext,
        appState: AppState,
        focusAnchor: CardMenuAnchor,
        scrollState: ShelfScrollState,
        cardInsertion: CardInsertionModel,
        showRequest: ShowRequest?,
        unavailableHotkeySlots: Set<Int>,
        previewsAllowed: Bool,
        hideSecretsGeneration: Int,
        canRevealHidden: Bool,
        inCollection: Bool,
        displayedCount: Int,
        cardDimensions: CGSize,
        onReorderItem: @escaping (UUID, UUID, CollectionReorder.Side) -> Void,
        onReorderAccessibilityMove: @escaping (UUID, Int) -> Void
    )
    -> some View {
        ClipboardCard(
            item: item,
            isFocused: isFocused,
            focusAnchor: focusAnchor,
            shortcutNumber: idx < 9 ? idx + 1 : nil,
            revealsDetail: revealsDetail,
            detailSuppressed: context.detailSuppressed,
            scrollState: scrollState,
            pickNumber: pickNumber,
            hasSelection: hasSelection,
            showRequest: showRequest,
            isFlashing: isFlashing,
            unavailableHotkeySlots: unavailableHotkeySlots,
            isPrivacyBlurred: context.isBlurred,
            availableCollections: context.collections,
            revealedFromOutside: revealedFromOutside,
            secretRevealedFromOutside: secretRevealedFromOutside,
            previewsAllowed: previewsAllowed,
            mayFetchPreview: { [weak appState] in appState?.isHistoryLockedNow() == false },
            hideSecretsGeneration: hideSecretsGeneration,
            canRevealHidden: canRevealHidden,
            isSuggested: isSuggested,
            showsFirstCopyTime: context.showsFirstCopyTime,
            inCollection: inCollection,
            isPinned: item.isPinned,
            isRemote: item.isRemote || item.syncOrigin != nil,
            analysisPending: item.analysisPending,
            byteSize: item.byteSize,
            detectedLanguage: item.detectedLanguage,
            drawnStateHash: drawnHash,
            settings: context.cardSettings
        )
        .equatable()
        .modifier(CardDragSourceDimmer(itemID: item.id))
        .overlay {
            CardInsertionBarOverlay(itemID: item.id, model: cardInsertion)
        }
        .modifier(ConditionalCardDropModifier(
            isActive: context.acceptsReorderDrop,
            appState: appState,
            targetID: item.id,
            cardWidth: cardDimensions.width,
            canReorder: context.showsFirstCopyTime,
            insertion: cardInsertion,
            onReorder: { sourceID, side in
                onReorderItem(sourceID, item.id, side)
            }
        ))
        .accessibilityActions {
            reorderAccessibilityActions(
                for: item,
                at: idx,
                total: displayedCount,
                enabled: context.showsFirstCopyTime && !context.isBlurred,
                onMove: onReorderAccessibilityMove
            )
        }
    }

    @ViewBuilder
    private static func reorderAccessibilityActions(
        for item: ClipboardItem,
        at idx: Int,
        total: Int,
        enabled: Bool,
        onMove: @escaping (UUID, Int) -> Void
    )
    -> some View {
        if enabled, total > 1 {
            let itemID = item.id
            if idx > 0 {
                Button("Move Earlier") { onMove(itemID, -1) }
            }
            if idx + 1 < total {
                Button("Move Later") { onMove(itemID, 1) }
            }
        }
    }
}
