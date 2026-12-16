// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore
@testable import PestoMobile

@Suite("Habit tips in the library: Add copies on open and the AutoFill tip's second way in", .serialized)
@MainActor
struct MobileHabitTipBannerTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func state(_ defaults: UserDefaults) -> MobileAppState {
        let now = now
        let state = MobileAppState(
            historyLock: MobileHistoryLock(
                authenticator: StubUserAuthenticator(available: true, grants: true), grace: AuthenticationGrace(),
                isEnabled: { defaults.value(for: Setting.biometricLockEnabled) }
            ),
            clock: { now }
        )
        state.quickInsert = nil
        state.widget = nil
        return state
    }

    private func seed(_ kind: UsageEvidence.Kind, perDay: Int, days: Int, in defaults: UserDefaults) {
        let store = UsageEvidenceStore(defaults: defaults)
        for day in 0..<days {
            let date = Calendar.current.date(byAdding: .day, value: -day, to: now) ?? now
            for _ in 0..<perDay {
                store.record(kind, at: date)
            }
        }
    }

    @Test("enough Paste adds show the banner once, with the count, and use it up")
    func whenEnoughAdds_thenBannerOnce() {
        let defaults = ThrowawayDefaults.make()
        seed(.copyAddedByHand, perDay: 2, days: 3, in: defaults)
        let state = state(defaults)

        state.noteCopyAddedByHand(defaults: defaults, isLive: true)
        #expect(state.addCopiesTipCount == 6)
        #expect(defaults.value(for: Setting.addCopiesTipShown))

        state.dismissAddCopiesTip()
        state.noteCopyAddedByHand(defaults: defaults, isLive: true)
        #expect(state.addCopiesTipCount == nil)
        #expect(!defaults.value(for: Setting.addsCopiesOnOpen))
    }

    @Test("Turn On switches Add copies on open on and closes the banner")
    func whenTurnedOn_thenSettingOn() {
        let defaults = ThrowawayDefaults.make()
        seed(.copyAddedByHand, perDay: 2, days: 3, in: defaults)
        let state = state(defaults)
        state.noteCopyAddedByHand(defaults: defaults, isLive: true)

        state.turnOnAddCopiesFromTip(defaults: defaults)

        #expect(defaults.value(for: Setting.addsCopiesOnOpen))
        #expect(state.addCopiesTipCount == nil)
    }

    @Test("a test launch, the lock, or the setting already on: no banner and nothing used up")
    func whenNotLiveLockedOrOn_thenNoBanner() {
        let defaults = ThrowawayDefaults.make()
        seed(.copyAddedByHand, perDay: 2, days: 3, in: defaults)
        let state = state(defaults)

        state.noteCopyAddedByHand(defaults: defaults, isLive: false)
        defaults.set(true, for: Setting.biometricLockEnabled)
        state.noteCopyAddedByHand(defaults: defaults, isLive: true)
        defaults.set(false, for: Setting.biometricLockEnabled)
        defaults.set(true, for: Setting.addsCopiesOnOpen)
        state.noteCopyAddedByHand(defaults: defaults, isLive: true)

        #expect(state.addCopiesTipCount == nil)
        #expect(!defaults.value(for: Setting.addCopiesTipShown))
    }

    @Test("turning the lock on takes the banner away")
    func whenTheLockComesOn_thenTheBannerGoes() {
        let defaults = ThrowawayDefaults.make()
        seed(.copyAddedByHand, perDay: 2, days: 3, in: defaults)
        let state = state(defaults)
        state.noteCopyAddedByHand(defaults: defaults, isLive: true)

        defaults.set(true, for: Setting.biometricLockEnabled)
        state.historyLockSettingChanged()

        #expect(state.addCopiesTipCount == nil)
    }

    @Test("copying from Pesto and leaving it often offers the AutoFill tip, which stays once ever")
    func whenCopiedThenLeftOften_thenAutoFillTipOnce() {
        let defaults = ThrowawayDefaults.make()
        seed(.copiedThenLeft, perDay: 2, days: 3, in: defaults)
        let state = state(defaults)

        state.noteCopiedThenLeft(defaults: defaults, isLive: true)
        #expect(state.offersAutoFillTip)
        #expect(defaults.value(for: Setting.autoFillTipShown))

        state.dismissAutoFillTip()
        state.noteCopiedThenLeft(defaults: defaults, isLive: true)
        state.clipWasKept(defaults: defaults, isLive: true)
        #expect(!state.offersAutoFillTip)
    }

    @Test("with Insert from Pesto turned off on purpose, the habit offers no AutoFill tip")
    func whenInsertTurnedOff_thenNoAutoFillTip() {
        let defaults = ThrowawayDefaults.make()
        defaults.set(false, for: Setting.quickInsertEnabled)
        seed(.copiedThenLeft, perDay: 2, days: 3, in: defaults)
        let state = state(defaults)

        state.noteCopiedThenLeft(defaults: defaults, isLive: true)

        #expect(!state.offersAutoFillTip)
        #expect(!defaults.value(for: Setting.autoFillTipShown))
    }

    @Test("Review Your Setup hides its evidence while the contents are covered, as on the Mac")
    func whenCovered_thenSetupEvidenceHidden() {
        let state = state(ThrowawayDefaults.make())
        #expect(!state.hidesSetupEvidence)

        state.secretReveal.isHiddenByHand = true

        #expect(state.hidesSetupEvidence)
    }

    @Test("one tip at a time: while Add copies shows, the AutoFill habit waits and is not used up")
    func whenAddCopiesShowing_thenAutoFillWaits() {
        let defaults = ThrowawayDefaults.make()
        seed(.copyAddedByHand, perDay: 2, days: 3, in: defaults)
        seed(.copiedThenLeft, perDay: 2, days: 3, in: defaults)
        let state = state(defaults)
        state.noteCopyAddedByHand(defaults: defaults, isLive: true)

        state.noteCopiedThenLeft(defaults: defaults, isLive: true)

        #expect(!state.offersAutoFillTip)
        #expect(!defaults.value(for: Setting.autoFillTipShown))
    }
}
