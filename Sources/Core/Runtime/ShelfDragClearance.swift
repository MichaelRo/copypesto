// SPDX-License-Identifier: MIT
import CoreGraphics

/// Decides when the shelf lets a dragged clip through to the app behind it. While the pointer stays inside the panel
/// the whole shelf is live, so a clip dragged up reaches a collection chip as readily as one dragged sideways. Once
/// the pointer leaves the panel the shelf is cleared (invisible, click-through) and only wakes back up after a short
/// deliberate dwell over the chip strip; a fast downward sweep across the strip toward an app behind the cards stays
/// cleared so a drop behind them still lands.
public enum ShelfDragClearance {
    /// How long the pointer must rest over the chip strip after clearing before the shelf wakes back up.
    /// A fast downward sweep across the 40 pt bar passes through in ~20–50 ms and stays click-through; hovering
    /// deliberately over a collection chip crosses this threshold and wakes the shelf cleanly.
    public static let chipReentryDwell: Double = 0.12

    public enum Phase: Equatable, Sendable {
        case insidePanel
        case cleared(chipEnteredAt: Double? = nil)
    }

    public struct Step: Equatable, Sendable {
        public let isLive: Bool
        public let phase: Phase
    }

    /// `pointer` and `panelFrame` are in screen coordinates, with the origin at the bottom left.
    /// `now` is a monotonic timestamp in seconds.
    public static func step(pointer: CGPoint, panelFrame: CGRect, phase: Phase, now: Double) -> Step {
        switch phase {
        case .insidePanel:
            if panelFrame.contains(pointer) { return Step(isLive: true, phase: .insidePanel) }
            return Step(isLive: false, phase: .cleared())
        case let .cleared(chipEnteredAt):
            guard ShelfDragZone.isOverDropZone(pointer: pointer, panelFrame: panelFrame) else {
                return Step(isLive: false, phase: .cleared())
            }
            if let entered = chipEnteredAt {
                if now - entered >= chipReentryDwell {
                    return Step(isLive: true, phase: .insidePanel)
                }
                return Step(isLive: false, phase: .cleared(chipEnteredAt: entered))
            }
            return Step(isLive: false, phase: .cleared(chipEnteredAt: now))
        }
    }
}
