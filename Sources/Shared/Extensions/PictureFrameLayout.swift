// SPDX-License-Identifier: MIT
import SwiftUI

/// Places its one subview at the rect `frame` gives for the size offered, so a fitted picture sits where Core's
/// `PictureFrame` says on every card size without a `GeometryReader` (ADR 0015).
public struct PictureFrameLayout: Layout {
    public let frame: @Sendable (CGSize) -> CGRect

    public init(frame: @escaping @Sendable (CGSize) -> CGRect) {
        self.frame = frame
    }

    public func sizeThatFits(proposal: ProposedViewSize, subviews _: Subviews, cache _: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    public func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
        let rect = frame(bounds.size)
        for subview in subviews {
            subview.place(
                at: CGPoint(x: bounds.minX + rect.minX, y: bounds.minY + rect.minY),
                anchor: .topLeading,
                proposal: ProposedViewSize(rect.size)
            )
        }
    }
}
