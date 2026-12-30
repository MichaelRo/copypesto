// SPDX-License-Identifier: MIT

/// Watchdog decision for collection-chip `.onDrag` sessions (`beginPinboardDrag`): clears `draggingPinboardID` if a
/// chip drag cancels without invoking `performDrop`, and must not fire while the mouse button is still held (which
/// would let the shelf close mid-drag).
public enum DragStateFallback {
    public enum Decision: Equatable, Sendable {
        case checkAgain
        case clear
        case stop
    }

    public static func decide(stillThisDrag: Bool, buttonDown: Bool) -> Decision {
        guard stillThisDrag else { return .stop }
        return buttonDown ? .checkAgain : .clear
    }
}
