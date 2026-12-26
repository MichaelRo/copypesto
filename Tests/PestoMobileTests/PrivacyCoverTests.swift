// SPDX-License-Identifier: MIT
import SwiftUI
import Testing
import UIKit
@testable import PestoCore
@testable import PestoMobile

@Suite("The App Switcher cover")
@MainActor
struct PrivacyCoverTests {
    @Test("the background always covers, and coming back through inactive does not uncover")
    func whenInTheBackground_thenCoveredUntilActive() {
        for lockIsOn in [false, true] {
            var cover = PrivacyCover()
            cover.handle(.willDeactivate(lockIsOn: lockIsOn, isAuthenticating: false))
            cover.handle(.didEnterBackground)
            #expect(cover.isCovering)
            cover.handle(.willDeactivate(lockIsOn: lockIsOn, isAuthenticating: true))
            #expect(cover.isCovering, "a question does not lift a cover")
            cover.handle(.didActivate)
            #expect(!cover.isCovering)
        }
    }

    @Test("inactive covers with the lock on, but not for Pesto's own Face ID question")
    func whenInactive_thenOnlyTheLockCovers() {
        var cover = PrivacyCover()
        cover.handle(.willDeactivate(lockIsOn: false, isAuthenticating: false))
        #expect(!cover.isCovering)
        cover.handle(.willDeactivate(lockIsOn: true, isAuthenticating: true))
        #expect(!cover.isCovering)
        cover.handle(.willDeactivate(lockIsOn: true, isAuthenticating: false))
        #expect(cover.isCovering)
    }

    @Test("the window is over the scene as soon as the scene says it left")
    func whenTheSceneLeaves_thenCoveredInTheSameTurn() async throws {
        let scene = try await HostedScene.scene()
        let center = NotificationCenter()
        let lock = LockStub()
        let window = PrivacyCoverWindow(scene: scene, lock: lock.lock, center: center)
        #expect(window.isHidden)
        #expect(window.windowLevel > .alert)

        center.post(name: UIScene.willDeactivateNotification, object: scene)
        #expect(window.isHidden, "without the lock an alert may show over the library")
        center.post(name: UIScene.didEnterBackgroundNotification, object: scene)
        #expect(!window.isHidden)

        center.post(name: UIScene.didActivateNotification, object: scene)
        #expect(window.isHidden)
        #expect(lock.asked == 1)
    }

    @Test("with the lock on it covers the switcher, and stays until the lock screen has replaced the library")
    func whenTheLockCloses_thenUncoveredAfterIt() async throws {
        let scene = try await HostedScene.scene()
        let center = NotificationCenter()
        let lock = LockStub()
        lock.isOn = true
        lock.isLocked = true
        let window = PrivacyCoverWindow(scene: scene, lock: lock.lock, center: center)

        center.post(name: UIScene.willDeactivateNotification, object: scene)
        #expect(!window.isHidden)
        center.post(name: UIScene.didActivateNotification, object: scene)
        #expect(!window.isHidden, "the library may still be drawn behind it")

        _ = try await HostedScene.wait(for: "uncovered lock screen") { window.isHidden ? true : nil }
    }

    @Test("leaving again before the cover has lifted keeps it")
    func whenLeavingAgain_thenStillCovered() async throws {
        let scene = try await HostedScene.scene()
        let center = NotificationCenter()
        let lock = LockStub()
        lock.isOn = true
        lock.isLocked = true
        let window = PrivacyCoverWindow(scene: scene, lock: lock.lock, center: center)
        center.post(name: UIScene.didEnterBackgroundNotification, object: scene)
        center.post(name: UIScene.didActivateNotification, object: scene)
        center.post(name: UIScene.didEnterBackgroundNotification, object: scene)

        try await Task.sleep(for: .milliseconds(200))

        #expect(!window.isHidden)
        center.post(name: UIScene.didActivateNotification, object: scene)
        _ = try await HostedScene.wait(for: "uncovered lock screen") { window.isHidden ? true : nil }
    }

    @Test("Pesto's own question is known while it is asked, and only then")
    func whenAuthenticating_thenTheActivitySaysSo() async {
        let activity = AuthenticationActivity()
        #expect(!activity.isAsking)
        let during = await activity.during { activity.isAsking }
        #expect(during)
        #expect(!activity.isAsking)
    }
}

@MainActor
private final class LockStub {
    var isOn = false
    var isLocked = false
    var asked = 0

    var lock: PrivacyCoverWindow.Lock {
        .init(
            isOn: { self.isOn },
            isLockedNow: {
                self.asked += 1
                return self.isLocked
            },
            isAuthenticating: { false }
        )
    }
}
