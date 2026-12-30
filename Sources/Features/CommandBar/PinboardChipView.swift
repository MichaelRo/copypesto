// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import SwiftUI
import UniformTypeIdentifiers

/// Wraps a single CollectionChip with its own editing popover state so that
/// the edit UI floats over the overlay without distorting the NSPanel layout.
struct PinboardChipView: View {
    @Environment(\.pestoAccent) private var accent
    var pinboard: Pinboard
    var isSelected: Bool
    var onSelect: () -> Void
    var onDuplicate: () -> Void
    var onExport: () -> Void
    var onSave: (String, String, String) -> Void
    var onDelete: () -> Void
    var onDrop: (() -> Void)?
    /// Move Left (-1) and Move Right (+1): the same reorder as dragging, for the menu and VoiceOver.
    var onMove: ((Int) -> Void)?
    var canMoveLeft = false
    var canMoveRight = false
    var chipGeometry: ChipGeometryBox?
    var chipInsertion: ChipInsertionModel?
    var onReorderChip: ((UUID, CollectionReorder.Side) -> Void)?

    @Environment(AppState.self) private var appState: AppState
    @Environment(\.layoutDirection) private var layoutDirection
    @AppStorage(Setting.lockedCollections) private var lockedCollectionsStored: String
    @State private var isEditing = false
    @State private var isDropTarget = false

    private var isLocked: Bool {
        LockedCollections.ids(from: lockedCollectionsStored).contains(pinboard.id)
    }

    private func toggleLock() {
        let id = pinboard.id
        let locks = !isLocked
        Task { _ = await appState.setCollection(id, locked: locks) }
    }

    private var isDragSource: Bool {
        appState.draggingPinboardID == pinboard.id
    }

    private var isClipDropHighlighted: Bool {
        isDropTarget && appState.isDragging && appState.draggingPinboardID == nil
    }

    var body: some View {
        let chipColor = Color(hex: pinboard.colorHex) ?? accent
        CollectionChip(
            name: pinboard.name,
            symbolName: pinboard.symbolName,
            color: chipColor,
            isSelected: isSelected,
            isLocked: isLocked,
            isDropTargeted: isClipDropHighlighted,
            onSelect: onSelect
        )
        // The chip being dragged stays in the row at 35% opacity so the row never changes width, and one accent bar
        // marks the gap where it will land (`ChipRowDropDelegate`).
        .opacity(isDragSource ? DragVisualTokens.sourceDimmedOpacity : 1)
            .overlay {
                if let chipInsertion {
                    ChipInsertionBarOverlay(pinboardID: pinboard.id, model: chipInsertion)
                }
            }
            .background {
                GeometryReader { proxy in
                    Color.clear.preference(
                        key: ChipFramesKey.self, value: [pinboard.id: proxy.frame(in: .named(ChipFramesKey.space))]
                    )
                }
            }
            .onDrag {
                appState.beginPinboardDrag(pinboard.id)
                let provider = NSItemProvider()
                let idData = Data(pinboard.id.uuidString.utf8)
                provider.registerDataRepresentation(
                    forTypeIdentifier: DragTypes.collectionIDType,
                    visibility: .ownProcess
                ) { done in
                    done(idData, nil)
                    return nil
                }
                return provider
            } preview: {
                // Keep the drag preview in the exact CollectionChip geometry on an opaque capsule with 2 pt margin so
                // AppKit's drag snapshot never clips the curved stroke or drops contrast over dark/light surfaces.
                CollectionChip(
                    name: pinboard.name,
                    symbolName: pinboard.symbolName,
                    color: chipColor,
                    isSelected: true,
                    isLocked: isLocked
                )
                .background(Capsule(style: .circular).fill(Color.opaqueSurface))
                .padding(2)
            }
            .onDrop(
                of: [
                    UTType(exportedAs: DragTypes.collectionIDType),
                    UTType(exportedAs: DragTypes.clipIDType),
                    UTType.text,
                    UTType.data
                ],
                delegate: ChipDropDelegate(
                    appState: appState,
                    targetID: pinboard.id,
                    chipWidth: { chipGeometry?.frames[pinboard.id]?.width ?? 80 },
                    isRTL: layoutDirection == .rightToLeft,
                    isTargeted: $isDropTarget,
                    insertion: chipInsertion,
                    onClipDrop: { onDrop?() },
                    onChipReorder: onReorderChip,
                    acceptsClips: CollectionTargets.accepts(pinboard)
                )
            )
            .contextMenu {
                if pinboard.isSnippetsSmartCollection {
                    Button("New Snippet\u{2026}") { appState.openNewSnippet?() }
                } else {
                    Button("New Clip\u{2026}") {
                        appState.openNewClip?(pinboard.isSmart ? nil : pinboard.id)
                    }
                }
                Divider()
                Button("Edit…") { isEditing = true }
                Button("Duplicate") { onDuplicate() }
                Button("Export Collection\u{2026}") { onExport() }
                Button("Import Collection\u{2026}") { appState.importCollection?() }
                Divider()
                let isRTL = layoutDirection == .rightToLeft
                let leftDelta = isRTL ? 1 : -1
                let rightDelta = isRTL ? -1 : 1
                let canGoLeft = isRTL ? canMoveRight : canMoveLeft
                let canGoRight = isRTL ? canMoveLeft : canMoveRight
                Button("Move Left") { onMove?(leftDelta) }.disabled(!canGoLeft)
                Button("Move Right") { onMove?(rightDelta) }.disabled(!canGoRight)
                if !pinboard.isSmart {
                    Divider()
                    Button(isLocked ? "Unlock Collection" : "Lock Collection") { toggleLock() }
                }
                Divider()
                Button("Delete", role: .destructive) { onDelete() }
            }
            .accessibilityAction(named: "Edit") { isEditing = true }
            .accessibilityAction(named: "Duplicate") { onDuplicate() }
            .accessibilityAction(named: "Export") { onExport() }
            .accessibilityAction(named: "Import") { appState.importCollection?() }
            .accessibilityAction(named: "Delete") { onDelete() }
            .optionalAccessibilityAction(
                enabled: !pinboard.isSmart,
                name: isLocked ? "Unlock Collection" : "Lock Collection",
                action: toggleLock
            )
            .optionalAccessibilityAction(
                enabled: layoutDirection == .rightToLeft ? canMoveRight : canMoveLeft,
                name: "Move Left",
                action: {
                    onMove?(layoutDirection == .rightToLeft ? 1 : -1)
                    Announcer.announce(String(localized: "Moved \(pinboard.name) left"))
                }
            )
            .optionalAccessibilityAction(
                enabled: layoutDirection == .rightToLeft ? canMoveLeft : canMoveRight,
                name: "Move Right",
                action: {
                    onMove?(layoutDirection == .rightToLeft ? -1 : 1)
                    Announcer.announce(String(localized: "Moved \(pinboard.name) right"))
                }
            )
            .onChange(of: appState.isDragging) { _, dragging in
                if !dragging, isDropTarget { isDropTarget = false }
            }
            .help("\(pinboard.name) — right-click for options")
            .popover(isPresented: $isEditing, arrowEdge: .bottom) {
                CollectionEditPopover(
                    existing: pinboard,
                    onSave: { name, symbol, colorHex in
                        onSave(name, symbol, colorHex)
                    },
                    onDelete: onDelete
                )
                .environment(appState)
            }
    }
}

private extension View {
    @ViewBuilder
    func optionalAccessibilityAction(enabled: Bool, name: String, action: @escaping () -> Void) -> some View {
        if enabled {
            accessibilityAction(named: name, action)
        } else {
            self
        }
    }
}

/// Handles both clip-onto-collection drops (colored ring) and collection-chip reorder drops (2 pt accent bar),
/// matching `CardReorderDropDelegate`.
private struct ChipDropDelegate: DropDelegate {
    let appState: AppState
    let targetID: UUID
    let chipWidth: () -> CGFloat
    let isRTL: Bool
    @Binding var isTargeted: Bool
    var insertion: ChipInsertionModel?
    let onClipDrop: () -> Void
    var onChipReorder: ((UUID, CollectionReorder.Side) -> Void)?
    /// False on a smart collection, which fills itself from rules and takes no clip by hand.
    var acceptsClips = true

    private func side(for location: CGPoint) -> CollectionReorder.Side {
        let width = max(chipWidth(), 1)
        let logicalX = isRTL ? width - location.x : location.x
        return CollectionReorder.Side.at(x: logicalX, width: width)
    }

    func validateDrop(info _: DropInfo) -> Bool {
        if let sourceID = appState.draggingPinboardID {
            return sourceID != targetID && onChipReorder != nil
        }
        guard appState.isDragging, appState.draggingItemID != nil else { return false }
        return acceptsClips
    }

    func dropEntered(info: DropInfo) {
        if let sourceID = appState.draggingPinboardID {
            guard sourceID != targetID else { return }
            insertion?.update(CollectionReorder.InsertionBar(target: targetID, side: side(for: info.location)))
        } else if appState.isDragging, appState.draggingItemID != nil, acceptsClips {
            if !isTargeted {
                isTargeted = true
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            }
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        if let sourceID = appState.draggingPinboardID {
            guard sourceID != targetID else { return nil }
            insertion?.update(CollectionReorder.InsertionBar(target: targetID, side: side(for: info.location)))
            return DropProposal(operation: .move)
        }
        guard appState.isDragging, appState.draggingItemID != nil else {
            if isTargeted { isTargeted = false }
            return DropProposal(operation: .forbidden)
        }
        if isTargeted != acceptsClips { isTargeted = acceptsClips }
        return DropProposal(operation: acceptsClips ? .copy : .forbidden)
    }

    func dropExited(info _: DropInfo) {
        isTargeted = false
        insertion?.clearIfTargeting(targetID)
    }

    func performDrop(info: DropInfo) -> Bool {
        if let sourceID = appState.draggingPinboardID {
            defer {
                insertion?.clear()
                appState.isDragging = false
                appState.draggingPinboardID = nil
            }
            guard sourceID != targetID else { return false }
            onChipReorder?(sourceID, side(for: info.location))
            return true
        }
        defer {
            isTargeted = false
            appState.isDragging = false
        }
        guard appState.draggingItemID != nil, acceptsClips else { return false }
        onClipDrop()
        appState.draggingItemID = nil
        return true
    }
}

/// The frames of the collection chips, in the row's own coordinate space.
struct ChipFramesKey: PreferenceKey {
    static let space = "collectionChipRow"
    static let defaultValue: [UUID: CGRect] = [:]
    static func reduce(value: inout [UUID: CGRect], nextValue: () -> [UUID: CGRect]) {
        value.merge(nextValue()) { $1 }
    }
}

/// One drop for the whole row of chips, so a dragged chip is accepted (a move) wherever the pointer is in the row. The
/// chips stay in place while an accent capsule bar marks the gap where the dragged chip will land.
struct ChipRowDropDelegate: DropDelegate {
    let appState: AppState
    let baseOrder: [UUID]
    var isRTL = false
    let geometry: ChipGeometryBox
    let insertion: ChipInsertionModel
    let onCommit: ([UUID]) -> Void

    func validateDrop(info _: DropInfo) -> Bool {
        appState.draggingPinboardID != nil
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        guard let source = appState.draggingPinboardID else { return nil }
        let slots = geometry.frozenFrames ?? geometry.frames
        if geometry.frozenFrames == nil { geometry.frozenFrames = geometry.frames }
        let others = baseOrder.filter { $0 != source }
        let rawMids = others.compactMap { slots[$0]?.midX }
        guard rawMids.count == others.count else { return DropProposal(operation: .move) }
        let mids = isRTL ? rawMids.map { -$0 } : rawMids
        let pointerX = isRTL ? -info.location.x : info.location.x
        let current = (geometry.liveOrder ?? baseOrder).firstIndex(of: source) ?? 0
        let index = CollectionReorder.insertionIndex(slotMidXs: mids, pointerX: pointerX, currentIndex: current)
        let order = CollectionReorder.order(baseOrder, moving: source, toIndex: index)
        let bar = CollectionReorder.insertionBar(baseOrder, moving: source, toIndex: index)
        if order != geometry.liveOrder { geometry.liveOrder = order }
        insertion.update(bar)
        return DropProposal(operation: .move)
    }

    func dropExited(info _: DropInfo) {
        geometry.resetDrag()
        insertion.clear()
    }

    func performDrop(info: DropInfo) -> Bool {
        let currentBar = insertion.bar
        let currentLive = geometry.liveOrder
        let currentSlots = geometry.frozenFrames ?? geometry.frames
        defer {
            geometry.resetDrag()
            insertion.clear()
            appState.isDragging = false
            appState.draggingPinboardID = nil
        }
        guard let source = appState.draggingPinboardID else { return false }
        let order: [UUID]? = if let bar = currentBar, bar.target != source {
            CollectionReorder.order(baseOrder, moving: source, relativeTo: bar.target, side: bar.side)
        } else if let currentLive, currentLive != baseOrder {
            currentLive
        } else {
            Self.fallbackOrder(
                source: source,
                baseOrder: baseOrder,
                insertionBar: currentBar,
                slots: currentSlots,
                pointerX: info.location.x,
                isRTL: isRTL
            )
        }
        guard let order, order != baseOrder else { return false }
        onCommit(order)
        return true
    }

    /// Computes the drop order when `dropUpdated` last hit a child chip instead of the row background (so `liveOrder`
    /// was nil while `insertionBar` or `pointerX` still names the drop slot).
    static func fallbackOrder(
        source: UUID,
        baseOrder: [UUID],
        insertionBar: CollectionReorder.InsertionBar?,
        slots: [UUID: CGRect],
        pointerX: CGFloat,
        isRTL: Bool = false
    )
    -> [UUID]? {
        if let bar = insertionBar, bar.target != source {
            return CollectionReorder.order(baseOrder, moving: source, relativeTo: bar.target, side: bar.side)
        }
        let others = baseOrder.filter { $0 != source }
        let rawMids = others.compactMap { slots[$0]?.midX }
        guard rawMids.count == others.count, !others.isEmpty else { return nil }
        let mids = isRTL ? rawMids.map { -$0 } : rawMids
        let normalizedPointer = isRTL ? -pointerX : pointerX
        let current = baseOrder.firstIndex(of: source) ?? 0
        let index = CollectionReorder.insertionIndex(
            slotMidXs: mids, pointerX: normalizedPointer, currentIndex: current
        )
        return CollectionReorder.order(baseOrder, moving: source, toIndex: index)
    }
}

extension AppState {
    func cancelPinboardDragWatchdog() {
        pinboardDragWatchdog.token &+= 1
        pinboardDragWatchdog.task?.cancel()
        pinboardDragWatchdog.task = nil
    }

    /// Dropped, cancelled or cut short, a chip drag leaves the shelf or floating window without the keyboard.
    /// The drop handlers, which run now, finish first.
    func pinboardDragEnded() {
        cancelPinboardDragWatchdog()
        Task { @MainActor [weak self] in
            guard let self else { return }
            if isPinnedWindowVisible, !isOverlayVisible {
                onPinnedDragEnded?()
            } else {
                onDragEnded?()
            }
        }
    }

    func clearDragState() {
        draggingPinboardID = nil
        draggingItemID = nil
        isDragging = false
    }

    func pinnedWindowDidHide() {
        cancelHardSecretConfirmation(for: .pinnedWindow)
        if !isOverlayVisible { clearDragState() }
    }

    /// Starts a collection-chip drag and watches for mouse-up cancellation: dropping a chip back onto itself or outside
    /// a valid drop target inside the shelf never triggers `performDrop` or the global mouse-up monitor, so without a
    /// watchdog the chip stays dimmed (`0.35` opacity) and `isDragging` stays set until the shelf closes.
    func beginPinboardDrag(
        _ id: UUID,
        isButtonDown: @escaping @MainActor () -> Bool = { NSEvent.pressedMouseButtons & 1 == 1 },
        pollInterval: Duration = .milliseconds(100),
        settleDelay: Duration = .milliseconds(500)
    ) {
        pinboardDragWatchdog.token &+= 1
        let token = pinboardDragWatchdog.token
        pinboardDragWatchdog.task?.cancel()
        draggingItemID = nil
        isDragging = true
        draggingPinboardID = id
        pinboardDragWatchdog.task = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: pollInterval) } catch { return }
                guard let self, self.pinboardDragWatchdog.token == token else { return }
                switch DragStateFallback.decide(
                    stillThisDrag: self.draggingPinboardID == id,
                    buttonDown: isButtonDown()
                ) {
                case .checkAgain:
                    continue
                case .clear:
                    do { try await Task.sleep(for: settleDelay) } catch { return }
                    guard !Task.isCancelled, self.pinboardDragWatchdog.token == token,
                          self.draggingPinboardID == id else { return }
                    self.draggingPinboardID = nil
                    if self.draggingItemID == nil { self.isDragging = false }
                    return
                case .stop:
                    return
                }
            }
        }
    }
}
