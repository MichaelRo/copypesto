// SPDX-License-Identifier: MIT
import CoreGraphics

/// Where the permission panel goes, in Cocoa coordinates: beside the System Settings window, never over it while there
/// is room anywhere around it, and always whole on that window's display. With no room it keeps off the switches
/// first and covers as little as it can of the list, so it ends up over the sidebar.
public enum CompanionPlacement {
    public static let gap: CGFloat = 12
    static let sidebarWidth: CGFloat = 215
    static let switchesWidth: CGFloat = 90

    public static func frame(
        panel: CGSize, beside window: CGRect?, visibleFrames: [CGRect], fallbackScreen: Int
    )
    -> CGRect {
        guard let first = visibleFrames.first else { return CGRect(origin: .zero, size: panel) }
        guard let window else {
            let screen = visibleFrames.indices.contains(fallbackScreen) ? visibleFrames[fallbackScreen] : first
            return CGRect(
                x: screen.midX - panel.width / 2, y: screen.midY - panel.height / 2,
                width: panel.width, height: panel.height
            )
        }
        let screen = visibleFrames.max { shownArea(of: window, on: $0) < shownArea(of: window, on: $1) } ?? first
        let top = window.maxY - panel.height
        let origins = [
            CGPoint(x: window.maxX + gap, y: top),
            CGPoint(x: window.minX - gap - panel.width, y: top),
            CGPoint(x: window.midX - panel.width / 2, y: window.minY - gap - panel.height),
            CGPoint(x: window.midX - panel.width / 2, y: window.maxY + gap)
        ]
        let candidates = origins.map { clamped(CGRect(origin: $0, size: panel), to: screen) }
        if let free = candidates.first(where: { !$0.intersects(window) }) { return free }
        let list = CGRect(
            x: window.minX + sidebarWidth, y: window.minY,
            width: max(0, window.width - sidebarWidth), height: window.height
        )
        let switches = CGRect(
            x: window.maxX - switchesWidth, y: window.minY, width: switchesWidth, height: window.height
        )
        let corner = clamped(CGRect(origin: CGPoint(x: screen.minX, y: window.minY), size: panel), to: screen)
        return candidates.reduce(corner) { best, next in
            let bestCovers = (shownArea(of: best, on: switches), shownArea(of: best, on: list))
            return (shownArea(of: next, on: switches), shownArea(of: next, on: list)) < bestCovers ? next : best
        }
    }

    private static func shownArea(of window: CGRect, on screen: CGRect) -> CGFloat {
        let shown = window.intersection(screen)
        return shown.isNull ? 0 : shown.width * shown.height
    }

    private static func clamped(_ frame: CGRect, to screen: CGRect) -> CGRect {
        CGRect(
            x: max(screen.minX, min(frame.minX, screen.maxX - frame.width)),
            y: max(screen.minY, min(frame.minY, screen.maxY - frame.height)),
            width: frame.width, height: frame.height
        )
    }
}
