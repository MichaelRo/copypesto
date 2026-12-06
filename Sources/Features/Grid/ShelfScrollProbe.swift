// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// Tells `ActivityGate` that the shelf is moving (work that can wait starts when it stops) and reports the shelf's
/// horizontal scroll offset to the perf timeline, so `scripts/profile-scroll.sh` can fail a run in
/// which the shelf never moved: hitches are counted only while frames are produced, so a shelf that did not scroll
/// would otherwise read as a pass (P-06). The report is written only in a bench launch (`PerfTimeline` is recording).
private final class ScrollReport: @unchecked Sendable {
    private var last = -Double.infinity

    func note(_ offset: Double) {
        guard abs(offset - last) >= 8 else { return }
        last = offset
        PerfSignposts.shelf.event("shelfScroll", String(Int(offset)))
    }
}

extension View {
    func reportsScrollOffset() -> some View {
        modifier(ScrollOffsetReporter())
    }
}

private struct ScrollOffsetReporter: ViewModifier {
    @State private var report = ScrollReport()
    private let isRecording: Bool = {
        let configuration = RuntimeConfiguration.current
        return configuration.recordsPerfTimeline || configuration.usesRealPasteboard
    }()

    func body(content: Content) -> some View {
        content.onScrollGeometryChange(for: Double.self, of: { Double($0.contentOffset.x) }, action: { _, offset in
            ActivityGate.shared.noteActivity()
            if isRecording {
                PerfSignposts.shelf.event("scrollFrame", Self.bodyTotals())
                report.note(offset)
            }
        })
        .modifier(ScrollPhaseReporter(isRecording: isRecording))
    }

    /// Running totals, not `drain()`: `bench-shelf` drains the counts per step and must keep them.
    fileprivate static func bodyTotals() -> String {
        let totals = RenderProbe.shared.totals()
        return "cards=\(totals["ClipboardCard", default: 0]) bodyUs=\(totals["CardBodyUs", default: 0])"
    }
}

/// Present only in a bench launch, so a shipped shelf carries no extra phase observer.
private struct ScrollPhaseReporter: ViewModifier {
    let isRecording: Bool

    func body(content: Content) -> some View {
        if isRecording {
            content.onScrollPhaseChange { old, new in
                PerfSignposts.shelf.event("scrollPhase", "\(old)->\(new) \(ScrollOffsetReporter.bodyTotals())")
            }
        } else {
            content
        }
    }
}

/// Holds the pending programmatic scroll target outside `GridView`'s `@State`, so setting it does not re-run
/// `GridView.body`.
@MainActor
@Observable
final class ShelfScrollTrigger {
    var request: ShelfScrollRequest?
}

struct ShelfScrollObserver: View {
    let trigger: ShelfScrollTrigger
    let proxy: ScrollViewProxy

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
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
