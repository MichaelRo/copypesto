// SPDX-License-Identifier: MIT
import Testing
@testable import PestoCore

@Suite("Setup opens with link previews and other devices' copies on, once, for a new install")
struct OnboardingDefaultsTests {
    @Test("a new install gets both on")
    func whenFirstRun_thenBothOn() {
        let defaults = ThrowawayDefaults.make()

        OnboardingDefaults.applyOnce(defaults: defaults, isLive: true)

        #expect(defaults.value(for: Setting.linkPreviews))
        #expect(defaults.value(for: Setting.keepsRemoteCopies))
        #expect(defaults.value(for: Setting.onboardingDefaultsOffered))
    }

    @Test("a person who finished setup before this existed is never switched on")
    func whenAlreadyOnboarded_thenNothingChanges() {
        let defaults = ThrowawayDefaults.make()
        defaults.set(true, for: Setting.hasOnboarded)

        OnboardingDefaults.applyOnce(defaults: defaults, isLive: true)

        #expect(!defaults.value(for: Setting.linkPreviews))
        #expect(!defaults.value(for: Setting.keepsRemoteCopies))
        #expect(defaults.value(for: Setting.onboardingDefaultsOffered))
    }

    @Test("the answer is the person's after the first offer, so switching off sticks")
    func whenOfferedBefore_thenAnswerKept() {
        let defaults = ThrowawayDefaults.make()
        OnboardingDefaults.applyOnce(defaults: defaults, isLive: true)
        defaults.set(false, for: Setting.linkPreviews)
        defaults.set(false, for: Setting.keepsRemoteCopies)

        OnboardingDefaults.applyOnce(defaults: defaults, isLive: true)

        #expect(!defaults.value(for: Setting.linkPreviews))
        #expect(!defaults.value(for: Setting.keepsRemoteCopies))
    }

    @Test("a test or UI-test launch changes nothing")
    func whenNotLive_thenNothingChanges() {
        let defaults = ThrowawayDefaults.make()

        OnboardingDefaults.applyOnce(defaults: defaults, isLive: false)

        #expect(!defaults.value(for: Setting.linkPreviews))
        #expect(!defaults.value(for: Setting.onboardingDefaultsOffered))
    }

    @Test("the offer flag is a per-Mac marker: registered, not exported, and off to start with")
    func whenRegistered_thenPerMacMarker() {
        #expect(Setting.onboardingDefaultsOffered.name == "onboardingDefaultsOffered")
        #expect(Setting.onboardingDefaultsOffered.defaultValue == false)
        #expect(Setting.allNames.contains(Setting.onboardingDefaultsOffered.name))
        #expect(!SettingsBackupManager.backupKeys.contains(Setting.onboardingDefaultsOffered.name))
    }

    @Test("everywhere else the settings still start off, so only setup turns them on")
    func whenNoSetup_thenDefaultsStayOff() {
        #expect(Setting.linkPreviews.defaultValue == false)
        #expect(Setting.keepsRemoteCopies.defaultValue == false)
    }

    @Test("an explicit setting restored or imported before setup finishes is never overwritten")
    func whenValueAlreadyStored_thenNotOverwritten() {
        let defaults = ThrowawayDefaults.make()
        defaults.set(false, for: Setting.linkPreviews)

        OnboardingDefaults.applyOnce(defaults: defaults, isLive: true)

        #expect(!defaults.value(for: Setting.linkPreviews))
        #expect(defaults.value(for: Setting.keepsRemoteCopies))
    }

    @Test("calling applyOnce twice leaves the store unchanged the second time")
    func whenCalledTwice_thenIdempotent() {
        let defaults = ThrowawayDefaults.make()

        OnboardingDefaults.applyOnce(defaults: defaults, isLive: true)
        defaults.set(false, for: Setting.linkPreviews)
        OnboardingDefaults.applyOnce(defaults: defaults, isLive: true)

        #expect(!defaults.value(for: Setting.linkPreviews))
        #expect(defaults.value(for: Setting.keepsRemoteCopies))
    }

    @Test("a new Mac keeps clips for 90 days; a Mac set up earlier keeps its 30")
    func whenFirstRun_thenNinetyDaysOnlyForNewInstalls() {
        let fresh = ThrowawayDefaults.make()
        OnboardingDefaults.applyOnce(defaults: fresh, isLive: true)
        #expect(fresh.value(for: Setting.retentionDays) == 90)

        let earlier = ThrowawayDefaults.make()
        earlier.set(true, for: Setting.hasOnboarded)
        OnboardingDefaults.applyOnce(defaults: earlier, isLive: true)
        #expect(!earlier.hasValue(for: Setting.retentionDays))
        #expect(earlier.value(for: Setting.retentionDays) == 30)
    }

    @Test("a retention the person or an import already chose is never lengthened")
    func whenRetentionAlreadyChosen_thenKept() {
        let defaults = ThrowawayDefaults.make()
        defaults.set(7, for: Setting.retentionDays)
        OnboardingDefaults.applyOnce(defaults: defaults, isLive: true)
        #expect(defaults.value(for: Setting.retentionDays) == 7)
    }

    @Test("iOS passes its own onboarding state so fresh iPhones get 90 days while existing installs keep theirs")
    func whenAlreadyOnboardedOverrideProvided_thenRespected() {
        let freshIOS = ThrowawayDefaults.make()
        OnboardingDefaults.applyOnce(defaults: freshIOS, isLive: true, alreadyOnboarded: false)
        #expect(freshIOS.value(for: Setting.linkPreviews))
        #expect(freshIOS.value(for: Setting.keepsRemoteCopies))
        #expect(freshIOS.value(for: Setting.retentionDays) == 90)
        #expect(freshIOS.value(for: Setting.onboardingDefaultsOffered))

        let upgradedIOS = ThrowawayDefaults.make()
        OnboardingDefaults.applyOnce(defaults: upgradedIOS, isLive: true, alreadyOnboarded: true)
        #expect(!upgradedIOS.value(for: Setting.linkPreviews))
        #expect(!upgradedIOS.value(for: Setting.keepsRemoteCopies))
        #expect(!upgradedIOS.hasValue(for: Setting.retentionDays))
        #expect(upgradedIOS.value(for: Setting.retentionDays) == 30)
        #expect(upgradedIOS.value(for: Setting.onboardingDefaultsOffered))
    }
}
