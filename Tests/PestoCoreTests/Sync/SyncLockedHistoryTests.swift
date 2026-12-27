// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore

@Suite(
    "Sync controller: nothing turns on or lets a device in while the history is locked",
    .serialized,
    .timeLimit(.minutes(1))
)
@MainActor
final class SyncLockedHistoryTests: PairingCodeSuite {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("pesto-lock-sync-\(UUID().uuidString)")
    let time = TimeBox()
    private let locked = SyncFlow.failed(SyncCopy.historyLocked(.mac))

    deinit {
        try? FileManager.default.removeItem(at: folder)
    }

    private func grantExists(from approver: String, to joiner: String) -> Bool {
        FileManager.default.fileExists(
            atPath: layout.grants(approver).appendingPathComponent("\(joiner).pestogrant").path
        )
    }

    @Test("sync does not turn on, and no group is made")
    func whenLocked_thenSyncStaysOff() async throws {
        let mac = try SyncMac(name: "mac-a", folder: folder, time: time)
        mac.lock.isOn = true

        await mac.controller.turnOn()

        #expect(mac.controller.flow == locked)
        #expect(!mac.controller.isEnabled)
        #expect(layout.vaultFiles().isEmpty)

        mac.lock.isOn = false
        await mac.controller.turnOn()
        #expect(mac.controller.isEnabled)
    }

    @Test("a device's request is not offered, and an Allow that was already on screen gives out no key")
    func whenLocked_thenNoDeviceIsLetIn() async throws {
        let macs = try await groupAndNewcomer("mac-b")
        let (a, b) = (macs[0], macs[1])
        b.controller.askAnotherMac()
        a.controller.refresh()
        let pending = try #require(a.controller.pendingJoin)

        a.lock.isOn = true
        a.controller.allow(pending)

        #expect(!grantExists(from: "mac-a", to: "mac-b"))
        #expect(a.controller.flow == locked)
        a.controller.refresh()
        #expect(a.controller.pendingJoin == nil)

        a.lock.isOn = false
        a.controller.cancelFlow()
        a.controller.refresh()
        try a.controller.allow(#require(a.controller.pendingJoin))
        #expect(grantExists(from: "mac-a", to: "mac-b"))
    }

    @Test("no pairing code is shown or taken, and a scanned device is not let in")
    func whenLocked_thenCodesDoNothing() async throws {
        let macs = try await groupAndNewcomer("mac-b")
        let (a, b) = (macs[0], macs[1])
        b.controller.showPairingCode()
        let code = try payload(b)
        a.lock.isOn = true

        a.controller.showPairingCode()
        #expect(a.controller.flow == locked)
        a.controller.joinWithCode(code)
        #expect(a.controller.flow == locked)

        a.lock.isOn = false
        a.controller.cancelFlow()
        a.controller.joinWithCode(code)
        guard case .allowScanned = a.controller.flow else {
            Issue.record("expected the question about the scanned device, got \(a.controller.flow)")
            return
        }
        a.lock.isOn = true
        a.controller.allowScanned()
        #expect(!grantExists(from: "mac-a", to: "mac-b"))
    }

    @Test("sync is not reset, neither from the button nor by trying a failed reset again, and no new key is shown")
    func whenLocked_thenResetDoesNothing() async throws {
        let mac = try await groupAndNewcomer()[0]
        let key = try #require(mac.controller.showRecoveryKey())
        let vaults = layout.vaultFiles()
        mac.lock.isOn = true

        await mac.controller.reset()
        #expect(mac.controller.flow == locked)

        mac.controller.lastFailureRetryAction = .reset
        await mac.controller.retryLastFailure()
        #expect(mac.controller.flow == locked)

        #expect(layout.vaultFiles() == vaults)
        #expect(mac.controller.showRecoveryKey() == key)

        mac.lock.isOn = false
        await mac.controller.reset()
        let newKey = try #require(mac.controller.showRecoveryKey())
        #expect(newKey != key)
        #expect(mac.controller.flow == .recoveryKey(newKey))
    }

    @Test("a recovery key on screen goes away with the lock, and one made while it engaged is not shown")
    func whenItLocks_thenNoRecoveryKeyStaysOnScreen() async throws {
        let mac = try await groupAndNewcomer()[0]
        mac.controller.presentRecoveryKey()
        guard case .recoveryKey = mac.controller.flow else {
            Issue.record("expected the key on screen, got \(mac.controller.flow)")
            return
        }

        mac.lock.isOn = true
        mac.controller.historyDidLock()
        #expect(mac.controller.flow == .idle)

        mac.controller.showNewRecoveryKey("made meanwhile")
        #expect(mac.controller.flow == .idle)
    }

    @Test("a recovery key being typed goes away with the lock")
    func whenItLocks_thenATypedRecoveryKeyGoes() async throws {
        let mac = try await groupAndNewcomer()[0]
        mac.controller.beginRecoveryKeyEntry()
        #expect(mac.controller.flow == .enterRecoveryKey)

        mac.lock.isOn = true
        mac.controller.historyDidLock()

        #expect(mac.controller.flow == .idle)
    }

    @Test("a locked history asks no device for the key, and the list of devices goes away with the lock")
    func whenLocked_thenNoDeviceIsAsked() async throws {
        let newcomer = try await groupAndNewcomer("mac-b")[1]
        newcomer.lock.isOn = true
        let layout = SyncFolderLayout(root: folder)

        newcomer.controller.askAnotherMac()
        newcomer.controller.askForKey(from: "mac-a")
        #expect(!FileManager.default.fileExists(atPath: layout.joinRequest("mac-b").path))

        newcomer.controller.flow = .chooseApprover([])
        newcomer.controller.historyDidLock()
        #expect(newcomer.controller.flow == .idle)
    }

    @Test("a history that locks while the folder is being read turns nothing on")
    func whenItLocksDuringTurnOn_thenNoGroupIsMade() async throws {
        let mac = try SyncMac(name: "mac-a", folder: folder, time: time)
        mac.lock.locksAfterChecks = 1

        await mac.controller.turnOn()

        #expect(mac.controller.flow == locked)
        #expect(layout.vaultFiles().isEmpty)
    }

    @Test("a locked device that asked to join waits: it takes no recovery key and joins nothing")
    func whenTheJoinerIsLocked_thenItDoesNotJoin() async throws {
        let macs = try await groupAndNewcomer("mac-b")
        let (a, b) = (macs[0], macs[1])
        let key = try #require(a.controller.showRecoveryKey())
        b.lock.isOn = true

        await b.controller.useRecoveryKey(key)
        #expect(b.controller.flow == locked)
        b.controller.confirmJoin()
        #expect(!b.controller.isEnabled)

        b.lock.isOn = false
        b.controller.askAnotherMac()
        a.controller.refresh()
        try a.controller.allow(#require(a.controller.pendingJoin))
        b.lock.isOn = true
        b.controller.refresh()
        if case .pairing = b.controller.flow {} else { Issue.record("expected to wait, got \(b.controller.flow)") }
        #expect(!b.controller.isEnabled)
    }
}
