// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

struct CollectionChipStrip<Chip: View>: View {
    let chips: [LibraryChip]
    let destinations: Set<UUID>
    @ViewBuilder let chipView: (LibraryChip) -> Chip

    @Environment(MobileAppState.self) private var appState
    @Environment(\.pestoAccent) private var accent
    @Namespace private var viewport
    @State private var frames: [LibraryChip: CGRect] = [:]
    @State private var width: CGFloat = 0
    @State private var location: CGPoint?

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                GlassEffectContainer(spacing: 8) {
                    HStack(spacing: 8) {
                        ForEach(chips, id: \.self) { chip in
                            chipView(chip)
                                .overlay {
                                    if target(at: location).map(LibraryChip.collection) == chip {
                                        Capsule().strokeBorder(accent, lineWidth: 2)
                                            .allowsHitTesting(false)
                                            .accessibilityHidden(true)
                                    }
                                }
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
            .onDrop(of: [ClipDrag.clipIDType], delegate: CollectionChipDrop(
                track: { location = $0 },
                operationAt: { point in
                    target(at: point) != nil || edge(at: point) != nil ? .move : .forbidden
                },
                file: { providers, point in
                    guard let collectionID = target(at: point) else { return false }
                    return appState.fileDraggedClip(from: providers, into: collectionID)
                }
            ))
            .task(id: edge(at: location)) {
                guard let edge = edge(at: location) else { return }
                while !Task.isCancelled, let next = scrollTarget(at: edge) {
                    withAnimation(Motion.animation(.easeOut(duration: 0.18))) { proxy.scrollTo(next, anchor: .center) }
                    do {
                        try await Task.sleep(for: .milliseconds(220))
                    } catch {
                        return
                    }
                }
            }
        }
    }

    private func target(at point: CGPoint?) -> UUID? {
        guard let point else { return nil }
        return destinations.first { id in
            frames[.collection(id)]?.contains(point) == true
        }
    }

    private func edge(at point: CGPoint?) -> HorizontalEdge? {
        guard let point, width > 72, !destinations.isEmpty else { return nil }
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
    let track: (CGPoint?) -> Void
    let operationAt: (CGPoint) -> DropOperation
    let file: ([NSItemProvider], CGPoint) -> Bool

    func validateDrop(info: DropInfo) -> Bool {
        info.hasItemsConforming(to: [ClipDrag.clipIDType])
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        track(info.location)
        return DropProposal(operation: operationAt(info.location))
    }

    func dropExited(info _: DropInfo) {
        track(nil)
    }

    func performDrop(info: DropInfo) -> Bool {
        defer { track(nil) }
        return file(info.itemProviders(for: [ClipDrag.clipIDType]), info.location)
    }
}
