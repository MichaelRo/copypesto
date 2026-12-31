// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore
@testable import PestoMobile

@Suite("The one-time reminder that clips have neither sync nor a recent backup (ADR 0012)", .serialized)
@MainActor
struct MobileClipsAtRiskTests {
    /// Forced on, the reminder needs one clip instead of a hundred; the number itself is Core's (`MobileHabitTips`).
    private func library(_ defaults: UserDefaults, lock: MobileHistoryLock? = nil) async throws -> MobileTestLibrary {
        defaults.set(true, for: Setting.uitestShowsClipsAtRisk)
        let library = try await MobileTestLibrary(
            lock: lock,
            storeURL: FileManager.default.temporaryDirectory
                .appendingPathComponent("at-risk-\(UUID().uuidString).store"),
            defaults: defaults
        )
        library.state.quickInsert = nil
        library.state.widget = nil
        library.state.showsWelcome = false
        try await library.add("Only here")
        return library
    }

    @Test("clips with neither get the reminder, and it is used up only once it was on screen")
    func whenUnprotected_thenRemindedOnce() async throws {
        let defaults = ThrowawayDefaults.make()
        let state = try await library(defaults).state

        await state.noteClipsAtRisk()
        #expect(state.clipsAtRiskCount == 1)
        #expect(!defaults.value(for: Setting.clipsAtRiskShown), "another banner may have been in its place")

        state.clipsAtRiskWasShown()
        state.dismissClipsAtRisk()
        await state.noteClipsAtRisk()
        #expect(state.clipsAtRiskCount == nil)
    }

    @Test("with sync on, or a backup saved or restored lately, there is no reminder")
    func whenProtected_thenNoReminder() async throws {
        let defaults = ThrowawayDefaults.make()
        let state = try await library(defaults).state

        defaults.set(true, for: Setting.syncEnabled)
        await state.noteClipsAtRisk()
        #expect(state.clipsAtRiskCount == nil)

        defaults.set(false, for: Setting.syncEnabled)
        for key in [Setting.lastManualBackup, Setting.lastRestoredBackup] {
            defaults.set(Date.now, for: key)
            await state.noteClipsAtRisk()
            #expect(state.clipsAtRiskCount == nil)
            defaults.set(Date.distantPast, for: key)
        }
        await state.noteClipsAtRisk()
        #expect(state.clipsAtRiskCount == 1)
    }

    @Test("while the history is locked nothing is counted, and unlocking lets the reminder come")
    func whenLocked_thenWaitsForTheUnlock() async throws {
        let defaults = ThrowawayDefaults.make()
        let lock = MobileHistoryLock(
            authenticator: StubUserAuthenticator(available: true, grants: true), grace: AuthenticationGrace(),
            isEnabled: { defaults.value(for: Setting.biometricLockEnabled) }
        )
        let state = try await library(defaults, lock: lock).state
        defaults.set(true, for: Setting.biometricLockEnabled)
        lock.lock()
        await state.noteClipsAtRisk()
        #expect(state.clipsAtRiskCount == nil)
        #expect(!defaults.value(for: Setting.clipsAtRiskShown))

        await state.unlockHistory()
        let deadline = ContinuousClock.now + .seconds(10)
        while state.clipsAtRiskCount == nil, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(state.clipsAtRiskCount == 1)
    }

    @Test("a normal hosted launch without the switch never shows it")
    func whenNotLive_thenNothing() async throws {
        let defaults = ThrowawayDefaults.make()
        let state = try await library(defaults).state
        defaults.set(false, for: Setting.uitestShowsClipsAtRisk)
        await state.noteClipsAtRisk()
        #expect(state.clipsAtRiskCount == nil)
    }
}
