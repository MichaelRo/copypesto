// SPDX-License-Identifier: MIT
import PestoCore
import UIKit

/// The window that covers one scene, above its sheets and alerts. It is made ahead of time and drawn by UIKit, and it
/// follows the scene's own notifications: a view that SwiftUI updates a moment later misses the App Switcher's picture.
final class PrivacyCoverWindow: UIWindow {
    struct Lock {
        var isOn: () -> Bool
        var isLockedNow: () -> Bool
        var isAuthenticating: () -> Bool = { AuthenticationActivity.shared.isAsking }
    }

    private static let longestDismissal = Duration.seconds(1)
    /// How long iOS may take to make the scene active again once Pesto's question is answered.
    private static let longestReturn = Duration.milliseconds(500)

    private let lock: Lock
    private let drawing = PrivacyCoverController()
    private var cover = PrivacyCover()
    private var uncovering: Task<Void, Never>?
    private var question: Task<Void, Never>?

    init(scene: UIWindowScene, lock: Lock, center: NotificationCenter = .default) {
        self.lock = lock
        super.init(windowScene: scene)
        windowLevel = .alert + 1
        rootViewController = drawing
        isHidden = true
        accessibilityViewIsModal = true
        layoutIfNeeded()
        center.addObserver(self, selector: #selector(leaving), name: UIScene.willDeactivateNotification, object: scene)
        center.addObserver(self, selector: #selector(left), name: UIScene.didEnterBackgroundNotification, object: scene)
        center.addObserver(self, selector: #selector(back), name: UIScene.didActivateNotification, object: scene)
        if scene.activationState == .background { left() }
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        nil
    }

    @objc
    private func leaving() {
        cover.handle(.willDeactivate(lockIsOn: lock.isOn(), isAuthenticating: lock.isAuthenticating()))
        if cover.isCovering { return show() }
        guard lock.isOn() else { return }
        // Left for the App Switcher while the question was up, the scene says nothing more until the background.
        question?.cancel()
        question = Task { [weak self] in
            while !Task.isCancelled, self?.lock.isAuthenticating() == true {
                try? await Task.sleep(for: .milliseconds(100))
            }
            try? await Task.sleep(for: Self.longestReturn)
            guard !Task.isCancelled, let self else { return }
            cover.handle(.willDeactivate(lockIsOn: lock.isOn(), isAuthenticating: lock.isAuthenticating()))
            if cover.isCovering { show() }
        }
    }

    @objc
    private func left() {
        cover.handle(.didEnterBackground)
        show()
    }

    @objc
    private func back() {
        question?.cancel()
        question = nil
        let isLocked = lock.isLockedNow()
        cover.handle(.didActivate)
        guard !isHidden else { return }
        guard isLocked else { return isHidden = true }
        // The lock has just replaced the library, and SwiftUI draws that and closes the sheets a moment later.
        uncovering?.cancel()
        uncovering = Task { [weak self] in
            await self?.waitForLockScreen()
            guard !Task.isCancelled, let self, !cover.isCovering else { return }
            isHidden = true
        }
    }

    private func show() {
        uncovering?.cancel()
        uncovering = nil
        drawing.applyTheme()
        isHidden = false
        layoutIfNeeded()
        CATransaction.flush()
    }

    private func waitForLockScreen() async {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: Self.longestDismissal)
        repeat {
            try? await Task.sleep(for: .milliseconds(50))
        } while !Task.isCancelled && !presenters.isEmpty && clock.now < deadline
        guard !Task.isCancelled else {
            return
        }
        presenters.forEach { $0.dismiss(animated: false) }
    }

    /// The view controllers with a sheet of the library still open over the lock screen.
    private var presenters: [UIViewController] {
        (windowScene?.windows ?? []).filter { $0 !== self }.compactMap(\.rootViewController)
            .filter { $0.presentedViewController != nil }
    }
}
