// SPDX-License-Identifier: MIT
import CoreGraphics
import Foundation
import Testing
@testable import PestoCore

@Suite("PermissionCompanion")
struct PermissionCompanionTests {
    private static let window = CGRect(x: 100, y: 200, width: 715, height: 600)

    private func seen(_ window: CGRect? = Self.window, front: Bool = true) -> PermissionCompanion.Settings {
        .running(window: window, isInFront: front)
    }

    @Test("it stays hidden until the System Settings window is on screen")
    func whenSettingsIsStillOpening_thenHidden() {
        var companion = PermissionCompanion()

        companion.observe(trusted: false, settings: .notRunning, elapsed: 0.2)
        #expect(companion.phase == .opening)
        #expect(!companion.isVisible)

        companion.observe(trusted: false, settings: seen(), elapsed: 0.6)
        #expect(companion.phase == .guiding)
        #expect(companion.isVisible)
        #expect(companion.window == Self.window)
    }

    @Test("when no window turns up in four seconds it shows its steps anyway", arguments: [
        PermissionCompanion.Settings.notRunning, .running(window: nil, isInFront: true)
    ])
    func whenNoWindowIsFound_thenItShowsWithoutOne(settings: PermissionCompanion.Settings) {
        var companion = PermissionCompanion()

        companion.observe(trusted: false, settings: settings, elapsed: 3.9)
        #expect(!companion.isVisible)

        companion.observe(trusted: false, settings: settings, elapsed: 4)
        #expect(companion.isVisible)
        #expect(companion.window == nil)

        companion.observe(trusted: false, settings: seen(), elapsed: 5)
        #expect(companion.window == Self.window, "a window that turns up late is followed")
    }

    @Test("it steps aside while another app is in front, and comes back with System Settings")
    func whenAnotherAppIsInFront_thenItHides() {
        var companion = PermissionCompanion()
        companion.observe(trusted: false, settings: seen(), elapsed: 1)

        companion.observe(trusted: false, settings: seen(front: false), elapsed: 2)
        #expect(!companion.isVisible)
        #expect(companion.phase == .guiding)

        companion.observe(trusted: false, settings: seen(), elapsed: 3)
        #expect(companion.isVisible)
    }

    @Test("a minimised window hides it, and does not end it")
    func whenTheWindowIsMinimised_thenItHides() {
        var companion = PermissionCompanion()
        companion.observe(trusted: false, settings: seen(), elapsed: 1)

        companion.observe(trusted: false, settings: seen(nil), elapsed: 2)

        #expect(!companion.isVisible)
        #expect(companion.phase == .guiding)
    }

    @Test("closing System Settings ends it")
    func whenSettingsCloses_thenItEnds() {
        var companion = PermissionCompanion()
        companion.observe(trusted: false, settings: seen(), elapsed: 1)

        companion.observe(trusted: false, settings: .notRunning, elapsed: 2)

        #expect(companion.phase == .ended)
        #expect(!companion.isVisible)
    }

    @Test("the permission is noticed in any phase, also when it arrives as System Settings closes", arguments: [
        PermissionCompanion.Settings.notRunning,
        .running(window: Self.window, isInFront: true),
        .running(window: Self.window, isInFront: false)
    ])
    func whenTrusted_thenItSaysSo(settings: PermissionCompanion.Settings) {
        var opening = PermissionCompanion()
        opening.observe(trusted: true, settings: settings, elapsed: 0.2)
        #expect(opening.phase == .granted)
        #expect(opening.isVisible)

        var guiding = PermissionCompanion()
        guiding.observe(trusted: false, settings: seen(), elapsed: 1)
        guiding.observe(trusted: true, settings: settings, elapsed: 2)
        #expect(guiding.phase == .granted)
        #expect(guiding.isVisible)
    }

    @Test("the good news leaves by itself after eight seconds")
    func whenGrantedForAWhile_thenItEnds() {
        var companion = PermissionCompanion()
        companion.observe(trusted: true, settings: seen(), elapsed: 10)

        companion.observe(trusted: true, settings: seen(), elapsed: 17.9)
        #expect(companion.phase == .granted)

        companion.observe(trusted: true, settings: seen(), elapsed: 18)
        #expect(companion.phase == .ended)
    }

    @Test("help is offered after forty seconds of waiting, and not before")
    func whenItTakesLong_thenHelpIsOffered() {
        var companion = PermissionCompanion()
        companion.observe(trusted: false, settings: seen(), elapsed: 39)
        #expect(!companion.offersHelp)

        companion.observe(trusted: false, settings: seen(), elapsed: 40)
        #expect(companion.offersHelp)

        companion.observe(trusted: true, settings: seen(), elapsed: 41)
        #expect(!companion.offersHelp)
    }

    @Test("after ten minutes without an answer it stops watching")
    func whenNothingHappens_thenItGivesUp() {
        var companion = PermissionCompanion()
        companion.observe(trusted: false, settings: seen(), elapsed: 599)
        #expect(companion.phase == .guiding)

        companion.observe(trusted: false, settings: seen(), elapsed: 600)
        #expect(companion.phase == .ended)
        #expect(!companion.isVisible)
    }

    @Test("closed by the person, nothing brings it back")
    func whenDismissed_thenItStaysAway() {
        var companion = PermissionCompanion()
        companion.observe(trusted: false, settings: seen(), elapsed: 1)

        companion.dismiss()
        companion.observe(trusted: false, settings: seen(), elapsed: 2)
        companion.observe(trusted: true, settings: seen(), elapsed: 3)

        #expect(companion.phase == .ended)
        #expect(!companion.isVisible)
        #expect(!companion.offersHelp)
    }

    @Test("with the permission already on it says so at once, without System Settings")
    func whenAlreadyOn_thenItSaysSo() {
        var companion = PermissionCompanion()

        companion.observe(trusted: true, settings: .notRunning, elapsed: 0)

        #expect(companion.phase == .granted)
        #expect(companion.isVisible)
        #expect(companion.stage == .alreadyOn)
    }

    @Test("a permission turned on while it guides was not already on")
    func whenTurnedOnFromHere_thenNotAlreadyOn() {
        var companion = PermissionCompanion()
        companion.observe(trusted: false, settings: seen(), elapsed: 1)

        companion.observe(trusted: true, settings: seen(), elapsed: 9)
        companion.observe(trusted: true, settings: seen(), elapsed: 9.25)

        #expect(companion.phase == .granted)
        #expect(companion.stage == .granted)
    }

    @Test("on a Mac that allowed Pesto before, the help for a switch that is on but not working comes first")
    func whenItWasOnBefore_thenHelpAtOnce() {
        var companion = PermissionCompanion(history: .wasOn)

        companion.observe(trusted: false, settings: .notRunning, elapsed: 0.2)
        #expect(!companion.offersHelp)

        companion.observe(trusted: false, settings: seen(), elapsed: 1)
        #expect(companion.offersHelp)
    }
}

@Suite("AccessibilityPaneStyle")
struct AccessibilityPaneStyleTests {
    @Test("macOS 27.3 asks in its own words; earlier versions have the plain list", arguments: [
        (15, 0, AccessibilityPaneStyle.list), (26, 4, .list), (27, 2, .list), (27, 3, .override), (28, 0, .override)
    ])
    func whenAsked_thenTheStyleFitsTheVersion(major: Int, minor: Int, style: AccessibilityPaneStyle) {
        let version = OperatingSystemVersion(majorVersion: major, minorVersion: minor, patchVersion: 0)

        #expect(AccessibilityPaneStyle(version: version) == style)
    }
}
