// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore

@Suite("Sync controller: pairing code edge cases and iCloud propagation", .serialized, .timeLimit(.minutes(1)))
@MainActor
final class SyncPairingCodeEdgeTests: PairingCodeSuite {
    let folder = FileManager.default.temporaryDirectory
        .appendingPathComponent("pesto-pair-edge-\(UUID().uuidString)")
    let time = TimeBox()

    deinit {
        try? FileManager.default.removeItem(at: folder)
    }

    @Test("flow B: scanning a code before join.pestojoin arrives waits in waitingForPeer and advances on refresh")
    func whenJoinRequestArrivesAfterScan_thenWaitingForPeerAdvancesToAllow() async throws {
        let macs = try await groupAndNewcomer("mac-b")
        let (a, b) = (macs[0], macs[1])
        b.controller.showPairingCode()
        let code = try payload(b)
        let savedRequest = try #require(SyncSmallFile.read(layout.joinRequest("mac-b")))
        try FileManager.default.removeItem(at: layout.joinRequest("mac-b"))

        #expect(a.controller.scanPairingCode(code) == nil)
        #expect(a.controller.flow == .waitingForPeer(role: .join))

        a.controller.refresh()
        #expect(a.controller.flow == .waitingForPeer(role: .join))

        try savedRequest.write(to: layout.joinRequest("mac-b"), options: .atomic)
        a.controller.refresh()
        #expect(a.controller.flow == .allowScanned(name: "mac-b’s Mac", nameInUse: false))

        a.controller.allowScanned()
        #expect(a.controller.flow == .idle)
        #expect(try await joined(b))
    }

    @Test("flow A: scanning a code before identity.pestokey arrives waits in waitingForPeer and advances on refresh")
    func whenIdentityArrivesAfterScan_thenWaitingForPeerAdvancesToWaitingForApproval() async throws {
        let macs = try await groupAndNewcomer("iphone-b")
        let (a, b) = (macs[0], macs[1])
        a.controller.showPairingCode()
        let code = try payload(a)
        let savedIdentity = try #require(SyncSmallFile.read(layout.identity("mac-a")))
        try FileManager.default.removeItem(at: layout.identity("mac-a"))

        #expect(b.controller.scanPairingCode(code) == nil)
        #expect(b.controller.flow == .waitingForPeer(role: .approve))

        try savedIdentity.write(to: layout.identity("mac-a"), options: .atomic)
        b.controller.refresh()
        #expect(b.controller.flow == .waitingForApproval(name: "mac-a’s Mac"))
    }

    @Test("waitingForPeer expires after 5 minutes and clears on suspend or History Lock")
    func whenWaitingForPeerExpiresOrLocks_thenCodeEndsAndSecretClears() async throws {
        let macs = try await groupAndNewcomer("mac-b")
        let (a, b) = (macs[0], macs[1])
        b.controller.showPairingCode()
        let code = try payload(b)
        try FileManager.default.removeItem(at: layout.joinRequest("mac-b"))

        #expect(a.controller.scanPairingCode(code) == nil)
        #expect(a.controller.flow == .waitingForPeer(role: .join))

        a.controller.endPairingCode()
        #expect(a.controller.flow == .codeExpired)
        #expect(a.controller.pendingScannedOffer == nil)

        #expect(a.controller.scanPairingCode(code) == nil)
        #expect(a.controller.flow == .waitingForPeer(role: .join))
        time.advance(by: SyncPairingOffer.lifetime + SyncController.joinRequestClockSkew + 5)
        a.controller.refresh()
        #expect(a.controller.flow == .codeExpired)
        #expect(a.controller.pendingScannedOffer == nil)
    }

    @Test("a fresh pairing code clears ignored devices from earlier denials")
    func whenShowingNewCodeAfterDeny_thenSameDeviceCanJoin() async throws {
        let macs = try await groupAndNewcomer("iphone-b")
        let (a, b) = (macs[0], macs[1])
        a.controller.showPairingCode()
        try b.controller.joinWithCode(payload(a))
        a.controller.refresh()
        let denied = try #require(a.controller.pendingJoin)
        a.controller.deny(denied)

        a.controller.showPairingCode()
        try b.controller.joinWithCode(payload(a))
        a.controller.refresh()
        let allowed = try #require(a.controller.pendingJoin)
        a.controller.allow(allowed)
        #expect(try await joined(b))
    }

    @Test("scanning an already-connected peer's approve code refuses cleanly without breaking sync")
    func whenAlreadyConnectedScansApproveCode_thenRefusesCleanly() async throws {
        let macs = try await groupAndNewcomer("iphone-b")
        let (a, b) = (macs[0], macs[1])
        a.controller.showPairingCode()
        try b.controller.joinWithCode(payload(a))
        a.controller.refresh()
        try a.controller.allow(#require(a.controller.pendingJoin))
        _ = try await joined(b)
        b.controller.confirmJoin()

        a.controller.showPairingCode()
        let code = try payload(a)
        let refusal = b.controller.scanPairingCode(code)
        #expect(refusal == SyncCopy.alreadyInSync())
        #expect(b.controller.isEnabled)
        #expect(b.controller.flow == .idle)
    }

    @Test("flow B: a stale key at the same epoch is replaced when the grant arrives")
    func whenStaleKeyExistsAtSameEpoch_thenFlowBReplacesIt() async throws {
        let macs = try await groupAndNewcomer("mac-b")
        let (a, b) = (macs[0], macs[1])
        guard case let .needsKey(vault) = try SyncGroupManager.open(layout: layout, keyStore: b.keyStore) else {
            Issue.record("expected needsKey")
            return
        }
        try b.keyStore.saveSyncKey(.generate(), vaultID: vault.vaultID, epoch: vault.epoch)

        b.controller.showPairingCode()
        try a.controller.joinWithCode(payload(b))
        a.controller.allowScanned()
        #expect(try await joined(b))
        #expect(b.controller.flow != .needsKey)
    }
}
