// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

struct CollectionChipStrip<Chip: View>: View {
    let chips: [LibraryChip]
    let destinations: Set<UUID>
    let collections: [Pinboard]
    @ViewBuilder let chipView: (LibraryChip) -> Chip

    @Environment(MobileAppState.self) private var appState
    @Environment(\.layoutDirection) private var direction
    @Environment(\.pestoAccent) private var accent
    @Namespace private var viewport
    @State private var frames: [LibraryChip: CGRect] = [:]
    @State private var width: CGFloat = 0
    @State private var dropState: DropState?

    private struct DropState: Equatable {
        let kind: CollectionChipDrop.Kind
        let location: CGPoint
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                GlassEffectContainer(spacing: 8) {
                    HStack(spacing: 8) {
                        ForEach(chips, id: \.self) { chip in
                            chipView(chip)
                                .overlay { dropOverlay(for: chip) }
                                .id(chip)
                                .onGeometryChange(for: CGRect.self) { proxy in
                                    proxy.frame(in: .named(viewport))
                                } action: { frames[chip] = $0 }
                        }
                    }
                }
                .padding(.horizontal, CardGridLayout.margin)
                .padding(.vertical, 2)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            .fixedSize(horizontal: false, vertical: true)
            .coordinateSpace(name: viewport)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .onDrop(of: [ClipDrag.clipIDType, ClipDrag.collectionIDType], delegate: CollectionChipDrop(
                track: { kind, point in
                    dropState = kind.flatMap { k in point.map { DropState(kind: k, location: $0) } }
                },
                operationAt: { kind, point in
                    switch kind {
                    case .clip:
                        return clipTarget(at: point) != nil || edge(at: point, hasTargets: true) != nil
                            ? .move : .forbidden
                    case .collection:
                        let canScroll = edge(at: point, hasTargets: !collections.isEmpty) != nil
                        return collectionInsertion(at: point) != nil || canScroll ? .move : .forbidden
                    }
                },
                perform: { kind, providers, point in
                    switch kind {
                    case .clip:
                        switch clipTarget(at: point) {
                        case .pinned:
                            return appState.pinDraggedClip(from: providers)
                        case let .collection(id):
                            return appState.fileDraggedClip(from: providers, into: id)
                        case nil:
                            return false
                        }
                    case .collection:
                        guard let insertion = collectionInsertion(at: point) else { return false }
                        return appState.reorderDraggedCollection(
                            from: providers, relativeTo: insertion.id, side: insertion.side, among: collections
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
        }
    }

    @ViewBuilder
    private func dropOverlay(for chip: LibraryChip) -> some View {
        if let dropState {
            switch dropState.kind {
            case .clip:
                if let target = clipTarget(at: dropState.location), target.chip == chip {
                    Capsule().strokeBorder(accent, lineWidth: 2)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            case .collection:
                if case let .collection(id) = chip,
                   let insertion = collectionInsertion(at: dropState.location), insertion.id == id
                {
                    HStack(spacing: 0) {
                        if insertion.side == .after { Spacer(minLength: 0) }
                        Capsule()
                            .fill(accent)
                            .frame(width: 3)
                            .padding(.vertical, 4)
                            .offset(x: insertion.side == .before ? -4 : 4)
                        if insertion.side == .before { Spacer(minLength: 0) }
                    }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            }
        }
    }

    private enum ClipDropTarget {
        case pinned
        case collection(UUID)

        var chip: LibraryChip {
            switch self {
            case .pinned: .pinned
            case let .collection(id): .collection(id)
            }
        }
    }

    private func clipTarget(at point: CGPoint) -> ClipDropTarget? {
        if frames[.pinned]?.contains(point) == true { return .pinned }
        return destinations.first { id in
            frames[.collection(id)]?.contains(point) == true
        }.map(ClipDropTarget.collection)
    }

    private func collectionInsertion(at point: CGPoint) -> (id: UUID, side: CollectionReorder.Side)? {
        for chip in chips {
            guard case let .collection(id) = chip, let frame = frames[chip], frame.contains(point) else { continue }
            let localX = point.x - frame.minX
            let directedX = direction == .rightToLeft ? frame.width - localX : localX
            return (id, CollectionReorder.Side.at(x: directedX, width: frame.width))
        }
        return nil
    }

    private var activeEdge: HorizontalEdge? {
        guard let dropState else { return nil }
        return edge(at: dropState.location, hasTargets: dropState.kind == .clip || !collections.isEmpty)
    }

    private func edge(at point: CGPoint, hasTargets: Bool) -> HorizontalEdge? {
        guard width > 72, hasTargets else { return nil }
        if point.x < 26 { return .leading }
        if point.x > width - 26 { return .trailing }
        return nil
    }

    private func scrollTarget(at edge: HorizontalEdge) -> LibraryChip? {
        let clipped = chips.compactMap { chip -> (LibraryChip, CGFloat)? in
            guard let frame = frames[chip] else { return nil }
            let outside = edge == .leading ? -frame.minX : frame.maxX - width
            guard outside > 1 else { return nil }
            return (chip, outside)
        }
        return clipped.min(by: { $0.1 < $1.1 })?.0
    }
}

private struct CollectionChipDrop: DropDelegate {
    enum Kind {
        case clip
        case collection
    }

    let track: (Kind?, CGPoint?) -> Void
    let operationAt: (Kind, CGPoint) -> DropOperation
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
            track(nil, nil)
            return DropProposal(operation: .forbidden)
        }
        track(kind, info.location)
        return DropProposal(operation: operationAt(kind, info.location))
    }

    func dropExited(info _: DropInfo) {
        track(nil, nil)
    }

    func performDrop(info: DropInfo) -> Bool {
        defer { track(nil, nil) }
        guard let kind = kind(in: info) else { return false }
        let type = kind == .collection ? ClipDrag.collectionIDType : ClipDrag.clipIDType
        return perform(kind, info.itemProviders(for: [type]), info.location)
    }
}
