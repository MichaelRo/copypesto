// SPDX-License-Identifier: MIT
import SwiftUI

/// Holds programmatic scroll requests and `scrollPosition` outside `GridView`'s `@State`, so neither setting a
/// target nor SwiftUI writing back `$scrollPosition` during a scroll re-runs `GridView.body`.
@MainActor
@Observable
final class ShelfScrollTrigger {
    var request: ShelfScrollRequest?
    var scrollToStartToken = 0

    func scrollToStart() {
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
