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

    func scrollToStart(firstItemID: UUID? = nil) {
        leadingItemID = firstItemID
        scrollToStartToken &+= 1
    }
}

struct ShelfScrollContainer<Content: View>: View {
    let trigger: ShelfScrollTrigger
    @ViewBuilder let content: () -> Content
    @State private var scrollPosition = ScrollPosition(edge: .leading)

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                content()
            }
            .scrollPosition($scrollPosition)
            .onChange(of: trigger.scrollToStartToken) { _, _ in
                scrollPosition.scrollTo(edge: .leading)
                if let firstID = trigger.leadingItemID {
                    proxy.scrollTo(firstID, anchor: .leading)
                }
            }
            .task(id: trigger.scrollToStartToken) {
                guard trigger.scrollToStartToken > 0 else { return }
                // Re-apply after SwiftUI commits shrunk collection content so a deep horizontal offset never strands
                // a shorter collection off-screen, while automatic cancellation drops stale resets on rapid switches.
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
