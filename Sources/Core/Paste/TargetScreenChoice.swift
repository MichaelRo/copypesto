// SPDX-License-Identifier: MIT
import CoreGraphics

/// Which display Pesto's own windows (the shelf, the toast, the stack HUD, the floating window, an AI answer) appear
/// on.
/// One rule for all of them: the display of the app being pasted into, because that is where the person is looking.
/// Without a window to go by, the display under the pointer; without that, the first one.
public enum TargetScreenChoice {
    /// The index into `screenFrames` of the display to use, in Cocoa coordinates throughout.
    /// Checks strict half-open containment first so shared seams between adjacent displays stay deterministic, then
    /// falls back to closed-bounds inclusion so a pointer resting on the topmost (`y == maxY`) or rightmost
    /// (`x == maxX`) pixel edge of a stacked/side-by-side display still picks that display (B55).
    public static func index(windowCenter: CGPoint?, pointer: CGPoint, screenFrames: [CGRect]) -> Int? {
        guard !screenFrames.isEmpty else { return nil }
        if let windowCenter, let index = containingIndex(for: windowCenter, in: screenFrames) { return index }
        return containingIndex(for: pointer, in: screenFrames) ?? 0
    }

    private static func containingIndex(for point: CGPoint, in frames: [CGRect]) -> Int? {
        if let strict = frames.firstIndex(where: { $0.contains(point) }) { return strict }
        return frames.firstIndex { frame in
            point.x >= frame.minX && point.x <= frame.maxX && point.y >= frame.minY && point.y <= frame.maxY
        }
    }
}
