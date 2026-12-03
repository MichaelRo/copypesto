// SPDX-License-Identifier: MIT
public struct StepNavigation: Equatable, Sendable {
    public enum Adjustment: Sendable {
        case increment
        case decrement
    }

    public let stepCount: Int
    public private(set) var current: Int
    public private(set) var furthest: Int

    public init(stepCount: Int, current: Int = 1) {
        self.stepCount = max(stepCount, 1)
        let start = min(max(current, 1), self.stepCount)
        self.current = start
        furthest = start
    }

    /// A step already reached, so a permission or a required step is never skipped by a tap on a dot.
    public func canJump(to step: Int) -> Bool {
        (1...furthest).contains(step)
    }

    @discardableResult
    public mutating func jump(to step: Int) -> Bool {
        guard canJump(to: step) else { return false }
        current = step
        return true
    }

    @discardableResult
    public mutating func advance() -> Bool {
        guard current < stepCount else { return false }
        arrive(at: current + 1)
        return true
    }

    @discardableResult
    public mutating func retreat() -> Bool {
        guard current > 1 else { return false }
        current -= 1
        return true
    }

    /// For a flow that moves itself and reports where it is: the step is clamped and counts as reached.
    public mutating func arrive(at step: Int) {
        current = min(max(step, 1), stepCount)
        furthest = max(furthest, current)
    }

    @discardableResult
    public mutating func adjust(_ adjustment: Adjustment) -> Bool {
        switch adjustment {
        case .increment: current < furthest && jump(to: current + 1)
        case .decrement: retreat()
        }
    }
}

public enum StepSwipe: Equatable, Sendable {
    case next
    case previous

    /// A drag of at least 80 points that is mostly horizontal, so a vertical scroll never changes the step. The
    /// next step lies toward the leading edge's opposite side: left in a left-to-right layout.
    public init?(width: Double, height: Double, rightToLeft: Bool) {
        guard abs(width) >= 80, abs(height) <= abs(width) / 2 else { return nil }
        let towardTrailingEdge = rightToLeft ? width > 0 : width < 0
        self = towardTrailingEdge ? .next : .previous
    }
}
