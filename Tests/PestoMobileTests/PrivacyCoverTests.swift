// SPDX-License-Identifier: MIT
import SwiftUI
import Testing
import UIKit
@testable import PestoCore
@testable import PestoMobile

extension MobilePasteboardGlobals {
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

        @Test("left for the switcher while Pesto's own question was up, it is covered once the question is gone")
        func whenTheQuestionEndsAndTheSceneIsStillAway_thenCovered() async throws {
            let scene = try await HostedScene.scene()
            let center = NotificationCenter()
            let lock = LockStub()
            lock.isOn = true
            lock.isAuthenticating = true
            let window = PrivacyCoverWindow(scene: scene, lock: lock.lock, center: center)
            center.post(name: UIScene.willDeactivateNotification, object: scene)
            #expect(window.isHidden, "the question itself shows over the library")

            lock.isAuthenticating = false
            _ = try await HostedScene.wait(for: "the cover") { window.isHidden ? nil : true }

            center.post(name: UIScene.didActivateNotification, object: scene)
            #expect(window.isHidden)
        }

        @Test("an answered question does not cover the library it came back to")
        func whenTheQuestionIsAnswered_thenNothingCovers() async throws {
            let scene = try await HostedScene.scene()
            let center = NotificationCenter()
            let lock = LockStub()
            lock.isOn = true
            lock.isAuthenticating = true
            let window = PrivacyCoverWindow(scene: scene, lock: lock.lock, center: center)
            center.post(name: UIScene.willDeactivateNotification, object: scene)
            lock.isAuthenticating = false
            center.post(name: UIScene.didActivateNotification, object: scene)

            try await Task.sleep(for: .milliseconds(900))

            #expect(window.isHidden)
        }

        @Test("the library puts a cover over its scene, and VoiceOver reads nothing behind it")
        func whenTheLibraryIsShown_thenItsSceneHasACover() async throws {
            let scene = try await HostedScene.scene()
            let before = Set(scene.windows.map(ObjectIdentifier.init))
            let state = try await MobileTestLibrary()
            let window = UIWindow(windowScene: scene)
            window.rootViewController = UIHostingController(rootView: LibraryRootView().environment(state.state))
            window.isHidden = false
            defer { window.isHidden = true }

            let cover = try await HostedScene.wait(for: "the cover's window") {
                scene.windows.first { $0 is PrivacyCoverWindow && !before.contains(ObjectIdentifier($0)) }
            }

            #expect(cover.isHidden)
            #expect(cover.accessibilityViewIsModal)
        }

        @Test("the cover is Pesto's jar in the theme's colors, light and dark, and follows a new theme")
        func whenCovering_thenTheThemeDrawsIt() throws {
            let defaults = ThrowawayDefaults.make()
            let cover = PrivacyCoverController(defaults: defaults)
            cover.loadViewIfNeeded()
            let jar = try #require(cover.view.subviews.compactMap { $0 as? UIImageView }.first)
            #expect(jar.image?.renderingMode == .alwaysTemplate)

            for theme in AppTheme.allCases {
                defaults.set(theme.rawValue, for: Setting.appTheme)
                for style in [UIUserInterfaceStyle.light, .dark] {
                    cover.overrideUserInterfaceStyle = style
                    cover.applyTheme()
                    let isDark = style == .dark
                    #expect(
                        cover.view.backgroundColor == Self.color(theme.groundHex(dark: isDark)),
                        "\(theme) \(isDark)"
                    )
                    #expect(jar.tintColor == Self.color(theme.accentHex(dark: isDark)), "\(theme) \(isDark)")
                }
            }
        }

        @Test("a theme chosen after the window was made is the one that covers")
        func whenTheThemeChanged_thenTheCoverHasIt() async throws {
            let scene = try await HostedScene.scene()
            let center = NotificationCenter()
            let window = PrivacyCoverWindow(scene: scene, lock: LockStub().lock, center: center)
            let stored = AppDefaults.store.value(for: Setting.appTheme)
            defer { AppDefaults.store.set(stored, for: Setting.appTheme) }

            AppDefaults.store.set(AppTheme.mortar.rawValue, for: Setting.appTheme)
            center.post(name: UIScene.didEnterBackgroundNotification, object: scene)

            let isDark = window.traitCollection.userInterfaceStyle == .dark
            #expect(window.rootViewController?.view.backgroundColor
                == Self.color(AppTheme.mortar.groundHex(dark: isDark)))
        }

        private static func color(_ hex: String) -> UIColor? {
            Color(hex: hex).map(UIColor.init)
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
}

@MainActor
private final class LockStub {
    var isOn = false
    var isLocked = false
    var isAuthenticating = false
    var asked = 0

    var lock: PrivacyCoverWindow.Lock {
        .init(
            isOn: { self.isOn },
            isLockedNow: {
                self.asked += 1
                return self.isLocked
            },
            isAuthenticating: { self.isAuthenticating }
        )
    }
}
