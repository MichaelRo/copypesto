// SPDX-License-Identifier: MIT
/// The Mac welcome's two pages: what Pesto does with the paste permission, then a place to try it (ADR 0012).
public struct OnboardingProgress: Equatable, Sendable {
    public enum Screen: Int, Equatable, Sendable, CaseIterable {
        case welcome = 1
        case practice
    }

    public var keyReady: Bool
    public var movedOn: Bool

    public init(keyReady: Bool, movedOn: Bool = false) {
        self.keyReady = keyReady
        self.movedOn = movedOn
    }

    /// Nothing can be saved without the encryption key, so the practice page waits for it.
    public var screen: Screen {
        movedOn && keyReady ? .practice : .welcome
    }

    public var canStepBack: Bool {
        screen == .practice
    }

    public mutating func stepBack() {
        movedOn = false
    }
}
