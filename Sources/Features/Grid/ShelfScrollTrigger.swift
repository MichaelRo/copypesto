// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI
import Synchronization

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
    @ObservationIgnored private let liveOffsetX = Mutex<CGFloat>(0)

    nonisolated var scrollOffsetX: CGFloat {
        get { liveOffsetX.withLock { $0 } }
        set { liveOffsetX.withLock { $0 = newValue } }
    }

    func scrollToStart(firstItemID: UUID? = nil) {
        request = nil
        leadingItemID = firstItemID
        scrollToStartToken &+= 1
    }
}

/// Keeps collection-switch slide/fade state out of `GridView.body` so switching collections does not rebuild the
/// entire grid three times per animation.
@MainActor
@Observable
final class ShelfCollectionTransition {
    var shift: CGFloat = 0
    var opacity: Double = 1
}

struct ShelfCollectionTransitionView<Content: View>: View {
    let transition: ShelfCollectionTransition
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .offset(x: transition.shift)
            .opacity(transition.opacity)
    }
}

struct ShelfScrollContainer<Content: View>: View {
    private struct ScrollSample: Equatable {
        let offsetX: CGFloat
        let rawContentOffsetX: Double
    }

    let trigger: ShelfScrollTrigger
    @ViewBuilder let content: () -> Content
    @Environment(\.layoutDirection) private var layoutDirection
    @State private var scrollPosition = ScrollPosition(edge: .leading)
    /// Bumped only when resetting to start from a deep horizontal scroll: macOS `LazyHStack` can otherwise strand
    /// a shorter collection's realized window past the end of its shrunk content width (Dec 18 #18).
    @State private var deepResetToken = 0
    @State private var scrollReport = ScrollReport()
    private let isRecordingScroll: Bool = {
        let configuration = RuntimeConfiguration.current
        return configuration.recordsPerfTimeline || configuration.usesRealPasteboard
    }()

    private func leadingOffset(for geometry: ScrollGeometry) -> CGFloat {
        if layoutDirection == .rightToLeft {
            max(0, geometry.contentSize.width + geometry.contentInsets.leading - geometry.visibleRect.maxX)
        } else {
            max(0, geometry.visibleRect.minX + geometry.contentInsets.leading)
        }
    }

    var body: some View {
        ScrollViewReader { proxy in
            scrollView
                .id(deepResetToken)
                .scrollPosition($scrollPosition)
                .reportsScrollPhase(isRecording: isRecordingScroll)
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

    @ViewBuilder
    private var scrollView: some View {
        if isRecordingScroll {
            ScrollView(.horizontal, showsIndicators: false) {
                content()
            }
            .onScrollGeometryChange(
                for: ScrollSample.self,
                of: { geometry in
                    ScrollSample(
                        offsetX: leadingOffset(for: geometry),
                        rawContentOffsetX: Double(geometry.contentOffset.x)
                    )
                },
                action: { _, sample in
                    trigger.scrollOffsetX = sample.offsetX
                    trigger.scrolledPastStart = sample.offsetX > 200
                    PerfSignposts.shelf.event("scrollFrame", ScrollReport.bodyTotals())
                    scrollReport.note(sample.rawContentOffsetX)
                }
            )
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                content()
            }
            .onScrollGeometryChange(
                for: Bool.self,
                of: { geometry in
                    let offset = leadingOffset(for: geometry)
                    trigger.scrollOffsetX = offset
                    return offset > 200
                },
                action: { _, pastStart in
                    trigger.scrolledPastStart = pastStart
                }
            )
        }
    }
}
