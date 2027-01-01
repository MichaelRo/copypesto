// SPDX-License-Identifier: MIT
import Foundation
import SwiftData
import Testing
@testable import PestoCore
@testable import PestoMobile

@Suite("Ways out of a history that no key opens: a backup, Sync, or an empty start (ADR 0002)", .serialized)
@MainActor
final class MobileKeyRecoveryTests {
    private let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("pesto-recovery-\(UUID().uuidString)", isDirectory: true)
    private let defaults = ThrowawayDefaults.make()

    init() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    deinit {
        BlobEncryption.setMintingLocked(false)
        try? FileManager.default.removeItem(at: directory)
    }

    private var store: URL {
        directory.appendingPathComponent("clips.store")
    }

    private var marks: URL {
        directory.appendingPathComponent("marks", isDirectory: true)
    }

    /// A device with one clip on disk, opened again as if its key were gone.
    private func stranded(
        _ decision: KeyStartupDecision = .keyMissingWithExistingData, lockIsOn: Bool = false
    ) async throws
    -> MobileAppState {
        let before = try await MobileTestLibrary(storeURL: store, defaults: defaults)
        try await before.add("Cannot be opened")
        let state = MobileAppState(
            historyLock: MobileHistoryLock(
                authenticator: StubUserAuthenticator(available: true, grants: true), grace: AuthenticationGrace(),
                isEnabled: { lockIsOn }
            ),
            defaults: defaults
        )
        state.quickInsert = nil
        state.widget = nil
        state.syncMarksURL = marks
        let store = store
        state.boot(
            openers: .init(
                clips: { try ModelContainerSetup.openClips(storeURL: store) },
                inMemory: { try ModelContainerSetup.makeInMemory() }
            ),
            environment: { .testing() }, keyStartupCheck: { _ in decision }
        )
        #expect(state.keyRecoveryState == decision)
        return state
    }

    private func backup() throws -> URL {
        let url = directory.appendingPathComponent(KeyLossFixture.fileName)
        try KeyLossFixture.write(to: url)
        return url
    }

    private func clipCount(_ state: MobileAppState) throws -> Int {
        try ModelContext(#require(state.historyContainer)).fetchCount(FetchDescriptor<ClipboardItem>())
    }

    private func texts(_ state: MobileAppState) async throws -> [String] {
        await state.launchWork?.value
        let store = try #require(state.historyStore)
        store.refresh()
        try await store.waitForRefresh()
        return store.items.map(\.displayPreviewText)
    }

    @Test("opening a backup removes nothing; confirming it puts its clips in place of the unreadable ones")
    func whenRestored_thenTheBackupTakesTheirPlace() async throws {
        let state = try await stranded()
        let url = try backup()

        await #expect(throws: BackupError.wrongCredential) {
            _ = try await state.openBackup(at: url, credential: .passphrase("not it"))
        }
        let preview = try await state.openBackup(at: url, credential: .passphrase(KeyLossFixture.passphrase))
        #expect(await state.restorePreview(preview) == nil, "clips that cannot be read are not counted as already here")
        #expect(try clipCount(state) == 1, "nothing is removed before the person confirms")

        let summary = try #require(await state.restoreInPlaceOfUnreadable(preview))
        #expect(summary.restored == 1)
        #expect(state.keyRecoveryState != nil, "the screen stays until its result was read")
        #expect(state.unreadableWasReplaced)

        state.finishKeyRecovery()
        #expect(state.keyRecoveryState == nil)
        #expect(try await texts(state) == [KeyLossFixture.clipText])
        #expect(MobileAppState.lastKnownBackup(in: defaults) != nil, "it is not told to back up at once")
    }

    @Test("with the History Lock on, a backup can still be restored, and the history then opens locked")
    func whenTheLockIsOn_thenRestoreWorksAndLocks() async throws {
        let state = try await stranded(lockIsOn: true)
        let preview = try await state.openBackup(
            at: backup(), credential: .passphrase(KeyLossFixture.passphrase)
        )
        #expect(await state.restoreInPlaceOfUnreadable(preview)?.restored == 1)
        state.finishKeyRecovery()
        #expect(state.isHistoryLockedNow())
        await state.launchWork?.value
    }

    @Test("a Keychain that is only out of reach never lets a backup replace the history")
    func whenKeychainUnavailable_thenNothingIsReplaced() async throws {
        let state = try await stranded(.keychainUnavailable)
        let preview = try await state.openBackup(
            at: backup(), credential: .passphrase(KeyLossFixture.passphrase)
        )
        #expect(await state.restoreInPlaceOfUnreadable(preview) == nil)
        try state.startEmptyAfterKeyLoss()
        #expect(state.keyRecoveryState == .keychainUnavailable)
        #expect(try clipCount(state) == 1)
    }

    @Test("starting empty joins sync as a new device, so the old phone's log never gets a second writer")
    func whenStartedEmpty_thenSyncStartsFresh() async throws {
        defaults.set("old-phone", for: Setting.deviceID)
        defaults.set(true, for: Setting.syncEnabled)
        let state = try await stranded()

        try state.startEmptyAfterKeyLoss()

        #expect(try await texts(state).isEmpty)
        let id: String = defaults.value(for: Setting.deviceID)
        #expect(id != "old-phone")
        #expect(!defaults.value(for: Setting.syncEnabled))
    }

    /// The marks path is a folder nothing may be removed from, so the first step of the discard fails.
    @Test("when the unreadable clips cannot be removed, they stay, and so does the screen to try again")
    func whenTheDiscardFails_thenNothingIsLost() async throws {
        let state = try await stranded()
        let preview = try await state.openBackup(at: backup(), credential: .passphrase(KeyLossFixture.passphrase))
        try FileManager.default.createDirectory(at: marks, withIntermediateDirectories: true)
        try Data().write(to: marks.appendingPathComponent("held"))
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: marks.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: marks.path) }

        #expect(await state.restoreInPlaceOfUnreadable(preview) == nil)
        #expect(!state.unreadableWasReplaced)
        #expect(state.keyRecoveryState == .keyMissingWithExistingData)
        #expect(try clipCount(state) == 1)
        #expect(!defaults.value(for: Setting.recoveryRestoreUnfinished))
    }

    @Test("a restore that iOS cut short is told once, on the next launch")
    func whenTheRestoreWasCutShort_thenTheNextLaunchSaysSo() async throws {
        let library = try await MobileTestLibrary(defaults: defaults)
        library.state.tellOfUnfinishedRestore()
        #expect(library.state.notice == nil)

        defaults.set(true, for: Setting.recoveryRestoreUnfinished)
        library.state.tellOfUnfinishedRestore()
        #expect(library.state.notice?.text == BackupText.restoreUnfinished)
        #expect(!defaults.value(for: Setting.recoveryRestoreUnfinished))
    }

    @Test("a new phone filled from one with an empty history does not keep the old phone's place in sync")
    func whenOnlySyncStateCameOver_thenSyncStartsFresh() async {
        defaults.set("old-phone", for: Setting.deviceID)
        defaults.set(true, for: Setting.syncEnabled)
        let state = MobileAppState(defaults: defaults)
        state.quickInsert = nil
        state.widget = nil
        state.syncMarksURL = marks
        let inMemory = StorageBoot.Openers(
            clips: { try ModelContainerSetup.makeInMemory() }, inMemory: { try ModelContainerSetup.makeInMemory() }
        )
        state.boot(openers: inMemory, environment: { .testing() }, keyStartupCheck: { _ in .freshInstall })
        await state.launchWork?.value

        let id: String = defaults.value(for: Setting.deviceID)
        #expect(id != "old-phone")
        #expect(!defaults.value(for: Setting.syncEnabled))
    }

    @Test("the same phone starts sync fresh when its Keychain was out of reach at launch and Try Again reaches it")
    func whenTheKeychainAnswersOnTryAgain_thenSyncStartsFresh() async {
        defaults.set("old-phone", for: Setting.deviceID)
        defaults.set(true, for: Setting.syncEnabled)
        let state = MobileAppState(defaults: defaults)
        state.quickInsert = nil
        state.widget = nil
        state.syncMarksURL = marks
        let inMemory = StorageBoot.Openers(
            clips: { try ModelContainerSetup.makeInMemory() }, inMemory: { try ModelContainerSetup.makeInMemory() }
        )
        state.boot(openers: inMemory, environment: { .testing() }, keyStartupCheck: { _ in .keychainUnavailable })
        let idBefore: String = defaults.value(for: Setting.deviceID)
        #expect(idBefore == "old-phone", "nothing changes while the Keychain is out of reach")

        #expect(state.retryKeyRecovery(keyStartupCheck: { _ in .freshInstall }, relaunchActivate: false))
        await state.launchWork?.value

        let id: String = defaults.value(for: Setting.deviceID)
        #expect(id != "old-phone")
        #expect(!defaults.value(for: Setting.syncEnabled))
    }
}
