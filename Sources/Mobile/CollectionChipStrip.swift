// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI
import UniformTypeIdentifiers

struct CollectionChipStrip<Chip: View>: View {
    let chips: [LibraryChip]
    let destinations: Set<UUID>
    @Binding var draggingCollectionID: UUID?
    @ViewBuilder let chipView: (LibraryChip, Bool) -> Chip

    @Environment(MobileAppState.self) private var appState
    @Environment(LibraryModel.self) private var library
    @Environment(\.layoutDirection) private var direction
    @Environment(\.pestoAccent) private var accent
    @Namespace private var viewport
    @Namespace private var chipGlassNamespace
    @State private var geometry = ChipGeometryBox()
    @State private var activeDrop: ActiveDrop?
    @State private var activeEdge: HorizontalEdge?
    @State private var dropCommitCount = 0

    private enum ClipDropTarget: Equatable {
        case all
        case pinned
        case newCollection
        case collection(UUID)

        var chip: LibraryChip {
            switch self {
            case .all: .all
            case .pinned: .pinned
            case .newCollection: .newCollection
            case let .collection(id): .collection(id)
            }
        }
    }

    private enum ActiveDrop: Equatable {
        case clip(ClipDropTarget)
        case collection(id: UUID, side: CollectionReorder.Side)
    }

    private var hasAllChip: Bool {
        chips.contains(.all)
    }

    private var hasPinnedChip: Bool {
        chips.contains(.pinned)
    }

    private var collectionChipIDs: Set<UUID> {
        Set(chips.compactMap { if case let .collection(id) = $0 { id } else { nil } })
    }

    private var acceptsClipDrops: Bool {
        hasAllChip || hasPinnedChip || chips.contains(.newCollection) || !destinations
            .isDisjoint(with: collectionChipIDs)
    }

    private var acceptsCollectionDrops: Bool {
        collectionChipIDs.count > 1
    }

    var body: some View {
        ScrollViewReader { proxy in
            let scroller = ScrollView(.horizontal) {
                chipRow
                    .padding(.horizontal, CardGridLayout.margin)
                    .padding(.vertical, 2)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            .fixedSize(horizontal: false, vertical: true)
            .coordinateSpace(name: viewport)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { geometry.width = $0 }
            .onChange(of: chips) { _, current in
                let valid = Set(current)
                geometry.frames = geometry.frames.filter { valid.contains($0.key) }
            }

            if acceptsClipDrops || acceptsCollectionDrops {
                scroller
                    .onDrop(of: acceptedDropTypes, delegate: CollectionChipDrop(
                        update: { kind, point in
                            let resolved = resolveDrop(kind: kind, at: point)
                            if activeDrop != resolved.target { activeDrop = resolved.target }
                            if activeEdge != resolved.edge { activeEdge = resolved.edge }
                            return resolved.operation
                        },
                        clear: {
                            if activeDrop != nil { activeDrop = nil }
                            if activeEdge != nil { activeEdge = nil }
                        },
                        perform: { kind, providers, point in
                            performDrop(kind: kind, providers: providers, at: point)
                        }
                    ))
                    .sensoryFeedback(.selection, trigger: activeDrop) { _, new in new != nil }
                    .sensoryFeedback(.impact(weight: .light), trigger: dropCommitCount)
                    .onChange(of: appState.isHistoryLocked) { _, locked in
                        if locked {
                            activeDrop = nil
                            activeEdge = nil
                            draggingCollectionID = nil
                        }
                    }
                    .task(id: activeEdge) {
                        guard let edge = activeEdge else { return }
                        while !Task.isCancelled, let next = scrollTarget(at: edge) {
                            withAnimation(Motion.animation(.pestoQuick)) { proxy.scrollTo(next, anchor: .center) }
                            do {
                                try await Task.sleep(for: .milliseconds(220))
                            } catch {
                                return
                            }
                        }
                    }
            } else {
                scroller
            }
        }
    }

    private func performDrop(kind: CollectionChipDrop.Kind, providers: [NSItemProvider], at point: CGPoint) -> Bool {
        let wasMultiSelect = kind == .clip && library.draggingClipIDs.count > 1
        defer {
            activeDrop = nil
            activeEdge = nil
            library.clearDrag()
            if kind == .collection { draggingCollectionID = nil }
        }
        let succeeded: Bool
        switch kind {
        case .clip:
            switch clipTarget(at: point) {
            case .all:
                succeeded = appState.unfileDraggedClip(from: providers)
            case .pinned:
                succeeded = appState.pinDraggedClip(from: providers)
            case .newCollection:
                succeeded = appState.beginCollection(fromDraggedClip: providers, in: library)
            case let .collection(id):
                succeeded = appState.fileDraggedClip(from: providers, into: id)
            case nil:
                succeeded = false
            }
        case .collection:
            guard let insertion = collectionInsertion(at: point) else { return false }
            succeeded = appState.reorderDraggedCollection(
                from: providers, relativeTo: insertion.id, side: insertion.side
            )
        }
        if succeeded {
            dropCommitCount &+= 1
            if wasMultiSelect { library.endSelection() }
        }
        return succeeded
    }

    @ViewBuilder
    private var chipRow: some View {
        if #available(iOS 26, *) {
            GlassEffectContainer(spacing: LibraryChip.spacing) { chipStack }
        } else {
            chipStack
        }
    }

    private var chipStack: some View {
        let space = viewport
        return HStack(spacing: LibraryChip.spacing) {
            ForEach(chips, id: \.self) { chip in
                chipItem(chip, isDropTargeted: isClipDropTargeted(chip))
                    .overlay { insertionOverlay(for: chip) }
                    .id(chip)
                    .onGeometryChange(for: CGRect.self) { proxy in
                        proxy.frame(in: .named(space))
                    } action: { geometry.frames[chip] = $0 }
            }
        }
        .animation(Motion.animation(.pestoQuick), value: activeDrop)
    }

    private func isClipDropTargeted(_ chip: LibraryChip) -> Bool {
        if case let .clip(target) = activeDrop { return target.chip == chip }
        return false
    }

    @ViewBuilder
    private func chipItem(_ chip: LibraryChip, isDropTargeted: Bool) -> some View {
        if #available(iOS 26, *) {
            chipView(chip, isDropTargeted)
                .glassEffectID(chip, in: chipGlassNamespace)
        } else {
            chipView(chip, isDropTargeted)
        }
    }

    private var acceptedDropTypes: [UTType] {
        var types: [UTType] = []
        if acceptsClipDrops { types.append(ClipDrag.clipIDType) }
        if acceptsCollectionDrops { types.append(ClipDrag.collectionIDType) }
        return types
    }

    @ViewBuilder
    private func insertionOverlay(for chip: LibraryChip) -> some View {
        if case let .collection(id, side) = activeDrop, chip == .collection(id) {
            HStack(spacing: 0) {
                if side == .after { Spacer(minLength: 0) }
                Capsule()
                    .fill(accent)
                    .frame(width: DragVisualTokens.insertionBarWidth, height: DragVisualTokens.chipInsertionHeight)
                    .shadow(color: accent.opacity(0.35), radius: DragVisualTokens.insertionGlowRadius)
                    .offset(x: side == .before ? -4 : 4)
                    .transition(.opacity)
                if side == .before { Spacer(minLength: 0) }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    private struct ResolvedDrop {
        let target: ActiveDrop?
        let edge: HorizontalEdge?
        let operation: DropOperation
    }

    private func resolveDrop(kind: CollectionChipDrop.Kind, at point: CGPoint) -> ResolvedDrop {
        let edge = edge(at: point)
        switch kind {
        case .clip:
            guard acceptsClipDrops else {
                return ResolvedDrop(target: nil, edge: nil, operation: .forbidden)
            }
            let target = clipTarget(at: point).map(ActiveDrop.clip)
            return ResolvedDrop(
                target: target, edge: edge, operation: target != nil || edge != nil ? .move : .forbidden
            )
        case .collection:
            guard acceptsCollectionDrops else {
                return ResolvedDrop(target: nil, edge: nil, operation: .forbidden)
            }
            let target = collectionInsertion(at: point).map { ActiveDrop.collection(id: $0.id, side: $0.side) }
            return ResolvedDrop(
                target: target, edge: edge, operation: target != nil || edge != nil ? .move : .forbidden
            )
        }
    }

    private func clipTarget(at point: CGPoint) -> ClipDropTarget? {
        if hasAllChip, geometry.frames[.all]?.contains(point) == true { return .all }
        if hasPinnedChip, geometry.frames[.pinned]?.contains(point) == true { return .pinned }
        if chips.contains(.newCollection), geometry.frames[.newCollection]?.contains(point) == true {
            return .newCollection
        }
        return destinations.first { id in
            collectionChipIDs.contains(id) && geometry.frames[.collection(id)]?.contains(point) == true
        }.map(ClipDropTarget.collection)
    }

    /// Resolves a collection-chip reorder slot across the whole row including inter-chip gaps (using
    /// `CollectionReorder.insertionIndex` with deadband), eliminating `.forbidden` flashes between chips.
    private func collectionInsertion(at point: CGPoint) -> (id: UUID, side: CollectionReorder.Side)? {
        let orderedIDs = chips.compactMap { if case let .collection(id) = $0 { id } else { nil } }
        guard orderedIDs.count > 1 else { return nil }
        let slots: [(UUID, CGRect)] = orderedIDs.compactMap { id in
            guard let frame = geometry.frames[.collection(id)] else { return nil }
            return (id, frame)
        }
        guard slots.count == orderedIDs.count else { return nil }
        let minEdge = slots.map(\.1.minX).min() ?? 0
        let maxEdge = slots.map(\.1.maxX).max() ?? 0
        guard point.x >= minEdge - 12, point.x <= maxEdge + 12 else { return nil }

        if let source = draggingCollectionID, orderedIDs.contains(source) {
            let others = slots.filter { $0.0 != source }
            let mids = others.map { direction == .rightToLeft ? -($0.1.midX) : $0.1.midX }
            let pointerX = direction == .rightToLeft ? -point.x : point.x
            let current = orderedIDs.firstIndex(of: source) ?? 0
            let index = CollectionReorder.insertionIndex(slotMidXs: mids, pointerX: pointerX, currentIndex: current)
            guard let bar = CollectionReorder.insertionBar(orderedIDs, moving: source, toIndex: index) else {
                return nil
            }
            return (bar.target, bar.side)
        }
        guard let nearest = slots.min(by: { abs($0.1.midX - point.x) < abs($1.1.midX - point.x) }) else { return nil }
        let localX = point.x - nearest.1.minX
        let directedX = direction == .rightToLeft ? nearest.1.width - localX : localX
        return (nearest.0, CollectionReorder.Side.at(x: directedX, width: nearest.1.width))
    }

    private func edge(at point: CGPoint) -> HorizontalEdge? {
        guard geometry.width > 72 else { return nil }
        if point.x < 26 { return .leading }
        if point.x > geometry.width - 26 { return .trailing }
        return nil
    }

    private func scrollTarget(at edge: HorizontalEdge) -> LibraryChip? {
        let clipped = chips.compactMap { chip -> (LibraryChip, CGFloat)? in
            guard let frame = geometry.frames[chip] else { return nil }
            let outside = edge == .leading ? -frame.minX : frame.maxX - geometry.width
            guard outside > 1 else { return nil }
            return (chip, outside)
        }
        return clipped.min(by: { $0.1 < $1.1 })?.0
    }
}

/// Non-observed storage for chip frames so horizontal scrolling never invalidates `CollectionChipStrip.body`.
@MainActor
private final class ChipGeometryBox {
    var frames: [LibraryChip: CGRect] = [:]
    var width: CGFloat = 0
}

private struct CollectionChipDrop: DropDelegate {
    enum Kind {
        case clip
        case collection
    }

    let update: (Kind, CGPoint) -> DropOperation
    let clear: () -> Void
    let perform: (Kind, [NSItemProvider], CGPoint) -> Bool

    private func kind(in info: DropInfo) -> Kind? {
        if info.hasItemsConforming(to: [ClipDrag.collectionIDType]) { return .collection }
        if info.hasItemsConforming(to: [ClipDrag.clipIDType]) { return .clip }
        return nil
    }

    func validateDrop(info: DropInfo) -> Bool {
        kind(in: info) != nil
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        guard let kind = kind(in: info) else {
            clear()
            return DropProposal(operation: .forbidden)
        }
        return DropProposal(operation: update(kind, info.location))
    }

    func dropExited(info _: DropInfo) {
        clear()
    }

    func performDrop(info: DropInfo) -> Bool {
        guard let kind = kind(in: info) else {
            clear()
            return false
        }
        let type = kind == .collection ? ClipDrag.collectionIDType : ClipDrag.clipIDType
        return perform(kind, info.itemProviders(for: [type]), info.location)
    }
}
