// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore

/// Finder kept the previous app icon after an update, because Launch Services still held the old bundle's record.
/// The app asks it to read the bundle again once per version and build, never in a test run.
@Suite("BundleRegistrationRefresh")
struct BundleRegistrationRefreshTests {
    private let info: [String: Any] = ["CFBundleShortVersionString": "1.9.0", "CFBundleVersion": "190"]

    @Test("the stamp names the version and the build, so a new build of the same version counts")
    func whenInfoHasBoth_thenTheStampHoldsBoth() {
        #expect(BundleRegistrationRefresh.stamp(info: info) == "1.9.0 (190)")
        #expect(BundleRegistrationRefresh.stamp(info: ["CFBundleShortVersionString": "1.9.0"]) == nil)
        #expect(BundleRegistrationRefresh.stamp(info: [:]) == nil)
        #expect(BundleRegistrationRefresh.stamp(info: nil) == nil)
    }

    @Test("the first launch ever refreshes and stores the stamp")
    func whenNothingIsStored_thenItRefreshesAndStores() {
        let defaults = ThrowawayDefaults.make()
        var refreshes = 0

        let refreshed = BundleRegistrationRefresh.runIfNeeded(info: info, defaults: defaults) { refreshes += 1 }

        #expect(refreshed)
        #expect(refreshes == 1)
        #expect(defaults.value(for: Setting.bundleRegistrationStamp) == "1.9.0 (190)")
    }

    @Test("the same version and build do nothing")
    func whenTheStampMatches_thenNothingRuns() {
        let defaults = ThrowawayDefaults.make()
        defaults.set("1.9.0 (190)", for: Setting.bundleRegistrationStamp)
        var refreshes = 0

        let refreshed = BundleRegistrationRefresh.runIfNeeded(info: info, defaults: defaults) { refreshes += 1 }

        #expect(!refreshed)
        #expect(refreshes == 0)
    }

    @Test("a new version, and a new build of the same version, each refresh once")
    func whenTheVersionOrBuildChanges_thenItRefreshesOnce() {
        let defaults = ThrowawayDefaults.make()
        defaults.set("1.8.0 (180)", for: Setting.bundleRegistrationStamp)
        var refreshes = 0

        for _ in 0..<2 {
            BundleRegistrationRefresh.runIfNeeded(info: info, defaults: defaults) { refreshes += 1 }
        }
        #expect(refreshes == 1)

        let rebuilt: [String: Any] = ["CFBundleShortVersionString": "1.9.0", "CFBundleVersion": "191"]
        for _ in 0..<2 {
            BundleRegistrationRefresh.runIfNeeded(info: rebuilt, defaults: defaults) { refreshes += 1 }
        }
        #expect(refreshes == 2)
        #expect(defaults.value(for: Setting.bundleRegistrationStamp) == "1.9.0 (191)")
    }

    @Test("the stamp is written after the refresh was requested, and an unreadable bundle never stores one")
    func whenTheStampIsWritten_thenItFollowsTheRequest() {
        let defaults = ThrowawayDefaults.make()
        var storedWhenRequested: String?

        BundleRegistrationRefresh.runIfNeeded(info: info, defaults: defaults) {
            storedWhenRequested = defaults.value(for: Setting.bundleRegistrationStamp)
        }
        #expect(storedWhenRequested?.isEmpty == true, "the old value stands while the request is made")

        let blank = ThrowawayDefaults.make()
        var refreshes = 0
        #expect(!BundleRegistrationRefresh.runIfNeeded(info: [:], defaults: blank) { refreshes += 1 })
        #expect(refreshes == 0)
        #expect(blank.value(for: Setting.bundleRegistrationStamp).isEmpty)
    }

    @Test("the setting is registered, so the settings export and reset know it")
    func whenListed_thenTheKeyIsInAllNames() {
        #expect(Setting.allNames.contains(Setting.bundleRegistrationStamp.name))
    }
}
