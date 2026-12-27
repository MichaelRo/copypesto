// SPDX-License-Identifier: MIT

/// When a scene is covered (ADR 0020). iOS takes the App Switcher's picture as the scene enters the background, and a
/// swipe straight to the switcher leaves it inactive with its content live. So the background always covers, and with
/// the History Lock on so does becoming inactive, unless the reason is Pesto's own question for Face ID or the
/// passcode. Only becoming active again uncovers, after the lock has been checked.
struct PrivacyCover: Equatable {
    enum Event {
        case willDeactivate(lockIsOn: Bool, isAuthenticating: Bool)
        case didEnterBackground
        case didActivate
    }

    private(set) var isCovering = false

    mutating func handle(_ event: Event) {
        switch event {
        case let .willDeactivate(lockIsOn, isAuthenticating):
            if lockIsOn, !isAuthenticating { isCovering = true }
        case .didEnterBackground:
            isCovering = true
        case .didActivate:
            isCovering = false
        }
    }
}
