// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI
import UniformTypeIdentifiers

struct CollectionChipStrip<Chip: View>: View {
    let chips: [LibraryChip]
    let destinations: Set<UUID>
    @Binding var draggingCollectionID: UUID?
    @ViewBuilder let chipView: (LibraryChip) -> Chip

    @Environment(MobileAppState.self) private var appState
    @Environment(LibraryModel.self) private var library
    @Environment(\.layoutDirection) private var direction
    @Environment(\.pestoAccent) private var accent
    @Namespace private var viewport
    @Namespace private var chipGlassNamespace
    @State private var geometry = ChipGeometryBox()
    @State private var activeDrop: ActiveDrop?
    @State private var activeEdge: HorizontalEdge?

    private enum ClipDropTarget: Equatable {
        case pinned
        case newCollection
        case collection(UUID)

        var chip: LibraryChip {
            switch self {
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

    private var hasPinnedChip: Bool {
        chips.contains(.pinned)
    }

    private var collectionChipIDs: Set<UUID> {
        Set(chips.compactMap { if case let .collection(id) = $0 { id } else { nil } })
    }

    private var acceptsClipDrops: Bool {
        hasPinnedChip || chips.contains(.newCollection) || !destinations.isDisjoint(with: collectionChipIDs)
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
                            if draggingCollectionID != nil { draggingCollectionID = nil }
                        },
                        perform: { kind, providers, point in
                            defer {
                                activeDrop = nil
                                activeEdge = nil
                                if kind == .collection { draggingCollectionID = nil }
                            }
                            switch kind {
                            case .clip:
                                switch clipTarget(at: point) {
                                case .pinned:
                                    return appState.pinDraggedClip(from: providers)
                                case .newCollection:
                                    return appState.beginCollection(fromDraggedClip: providers, in: library)
                                case let .collection(id):
                                    return appState.fileDraggedClip(from: providers, into: id)
                                case nil:
                                    return false
                                }
                            case .collection:
                                guard let insertion = collectionInsertion(at: point) else { return false }
                                return appState.reorderDraggedCollection(
                                    from: providers, relativeTo: insertion.id, side: insertion.side
                                )
                            }
                        }
                    ))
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
                chipItem(chip)
                    .overlay { dropOverlay(for: chip) }
                    .id(chip)
                    .onGeometryChange(for: CGRect.self) { proxy in
                        proxy.frame(in: .named(space))
                    } action: { geometry.frames[chip] = $0 }
            }
        }
    }

    @ViewBuilder
    private func chipItem(_ chip: LibraryChip) -> some View {
        if #available(iOS 26, *) {
            chipView(chip)
                .glassEffectID(chip, in: chipGlassNamespace)
        } else {
            chipView(chip)
        }
    }

    private var acceptedDropTypes: [UTType] {
        var types: [UTType] = []
        if acceptsClipDrops { types.append(ClipDrag.clipIDType) }
        if acceptsCollectionDrops { types.append(ClipDrag.collectionIDType) }
        return types
    }

    @ViewBuilder
    private func dropOverlay(for chip: LibraryChip) -> some View {
        switch activeDrop {
        case let .clip(target) where target.chip == chip:
            Capsule().strokeBorder(accent, lineWidth: 2)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        case let .collection(id, side) where chip == .collection(id):
            HStack(spacing: 0) {
                if side == .after { Spacer(minLength: 0) }
                Capsule()
                    .fill(accent)
                    .frame(width: 3)
                    .padding(.vertical, 4)
                    .offset(x: side == .before ? -4 : 4)
                if side == .before { Spacer(minLength: 0) }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        default:
            EmptyView()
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
        if hasPinnedChip, geometry.frames[.pinned]?.contains(point) == true { return .pinned }
        if chips.contains(.newCollection), geometry.frames[.newCollection]?.contains(point) == true {
            return .newCollection
        }
        return destinations.first { id in
            collectionChipIDs.contains(id) && geometry.frames[.collection(id)]?.contains(point) == true
        }.map(ClipDropTarget.collection)
    }

    private func collectionInsertion(at point: CGPoint) -> (id: UUID, side: CollectionReorder.Side)? {
        for chip in chips {
            guard case let .collection(id) = chip,
                  id != draggingCollectionID,
                  let frame = geometry.frames[chip],
                  frame.contains(point) else { continue }
            let localX = point.x - frame.minX
            let directedX = direction == .rightToLeft ? frame.width - localX : localX
            return (id, CollectionReorder.Side.at(x: directedX, width: frame.width))
        }
        return nil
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
