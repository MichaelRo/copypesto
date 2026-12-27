// SPDX-License-Identifier: MIT
import SwiftUI

/// Holds programmatic scroll requests and `scrollPosition` outside `GridView`'s `@State`, so neither setting a
/// target nor SwiftUI writing back `$scrollPosition` during a scroll re-runs `GridView.body`.
@MainActor
@Observable
final class ShelfScrollTrigger {
    var request: ShelfScrollRequest?
    var scrollToStartToken = 0
    var leadingItemID: UUID?
    /// Stored outside `@State` and `@Observable` so live scroll geometry updates never invalidate
    /// `ShelfScrollContainer.body` or rebuild `cardRow`.
    @ObservationIgnored var scrolledPastStart = false
    @ObservationIgnored var scrollOffsetX: CGFloat = 0

    func scrollToStart(firstItemID: UUID? = nil) {
        request = nil
        leadingItemID = firstItemID
        scrollToStartToken &+= 1
    }
}

struct ShelfScrollContainer<Content: View>: View {
    let trigger: ShelfScrollTrigger
    @ViewBuilder let content: () -> Content
    @Environment(\.layoutDirection) private var layoutDirection
    @State private var scrollPosition = ScrollPosition(edge: .leading)
    /// Bumped only when resetting to start from a deep horizontal scroll: macOS `LazyHStack` can otherwise strand
    /// a shorter collection's realized window past the end of its shrunk content width (Dec 18 #18).
    @State private var deepResetToken = 0

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                content()
            }
            .id(deepResetToken)
            .scrollPosition($scrollPosition)
            .onScrollGeometryChange(
                for: CGFloat.self,
                of: { geometry in
                    if layoutDirection == .rightToLeft {
                        max(0, geometry.contentSize.width + geometry.contentInsets.leading - geometry.visibleRect.maxX)
                    } else {
                        max(0, geometry.visibleRect.minX + geometry.contentInsets.leading)
                    }
                },
                action: { _, offset in
                    trigger.scrollOffsetX = offset
                    trigger.scrolledPastStart = offset > 200
                }
            )
            .onChange(of: trigger.scrollToStartToken) { _, _ in
                if trigger.scrolledPastStart {
                    trigger.scrolledPastStart = false
                    trigger.scrollOffsetX = 0
                    scrollPosition = ScrollPosition(edge: .leading)
                    deepResetToken &+= 1
                } else {
                    scrollPosition.scrollTo(edge: .leading)
                    if let firstID = trigger.leadingItemID {
                        proxy.scrollTo(firstID, anchor: .leading)
                    }
                }
            }
            .task(id: trigger.scrollToStartToken) {
                guard trigger.scrollToStartToken > 0 else { return }
                await Task.yield()
                guard !Task.isCancelled, trigger.request == nil else { return }
                scrollPosition.scrollTo(edge: .leading)
                if let firstID = trigger.leadingItemID {
                    proxy.scrollTo(firstID, anchor: .leading)
                }
            }
            .onChange(of: trigger.request) { _, request in
                guard let request else { return }
                if request.animated {
                    withAnimation(Motion.animation(.pestoMove)) {
                        proxy.scrollTo(request.id, anchor: .center)
                    }
                } else {
                    proxy.scrollTo(request.id, anchor: .center)
                }
            }
        }
    }
}
