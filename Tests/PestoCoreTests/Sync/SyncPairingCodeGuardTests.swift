// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore

/// One test per guard of the pairing code that the end-to-end suites do not isolate (ADR 0121): each fails when its
/// guard is removed.
@Suite(
    "Sync controller: each guard of a pairing code holds on its own (ADR 0121)",
    .serialized,
    .timeLimit(.minutes(1))
)
@MainActor
final class SyncPairingCodeGuardTests: PairingCodeSuite {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("pesto-pair-guard-\(UUID().uuidString)")
    let time = TimeBox()

    deinit {
        try? FileManager.default.removeItem(at: folder)
    }

    private func rewriteRequest(of mac: SyncMac, _ change: (inout SyncJoinRequest) -> Void) throws {
        let me = try #require(mac.controller.identity)
        var request = try SyncJoinRequest.parse(#require(SyncSmallFile.read(layout.joinRequest(me.deviceID))))
        change(&request)
        try request.signed(by: me.keys).serialized().write(to: layout.joinRequest(me.deviceID))
    }

    // MARK: Flow B: what the scanner pins

    @Test("flow B: a newcomer's request whose keys the provider swapped is refused at the scan")
    func whenTheProviderSwapsTheNewcomersKeys_thenTheScanIsRefused() async throws {
        let macs = try await groupAndNewcomer("mac-b")
        let (a, b) = (macs[0], macs[1])
        b.controller.showPairingCode()
        let thief = SyncDeviceKeys.generate()
        var request = try SyncJoinRequest.parse(#require(SyncSmallFile.read(layout.joinRequest("mac-b"))))
        request.keys = thief.publicKeys
        try request.signed(by: thief).serialized().write(to: layout.joinRequest("mac-b"))
        try a.controller.joinWithCode(payload(b))
        #expect(a.controller.flow == .failed(SyncCopy.codeDeviceNotFound()))
    }

    @Test("flow B: the scanner accepts only the newcomer's own untagged, fresh request to no one in this group")
    func whenTheNewcomersRequestIsNotTheCodesShape_thenTheScanIsRefused() async throws {
        let changes: [(String, (inout SyncJoinRequest) -> Void)] = [
            ("addressed to someone", { $0.approverKeyID = "someone" }),
            ("tagged", { $0.pairingTag = Data(repeating: 1, count: 32).base64EncodedString() }),
            ("for another group", { $0.vaultID = Data(repeating: 9, count: 16).hexString }),
            ("stale", { $0.createdAt = $0.createdAt.addingTimeInterval(-SyncController.joinRequestLifetime - 60) })
        ]
        for (label, change) in changes {
            let macs = try await groupAndNewcomer("mac-b")
            let (a, b) = (macs[0], macs[1])
            b.controller.showPairingCode()
            let code = try payload(b)
            try rewriteRequest(of: b, change)
            a.controller.joinWithCode(code)
            #expect(a.controller.flow == .failed(SyncCopy.codeDeviceNotFound()), "\(label)")
            try FileManager.default.removeItem(at: folder)
        }
    }

    @Test("flow B: a scanner in another group says the code is for another sync")
    func whenTheJoinersCodeIsForAnotherGroup_thenTheScannerSaysSo() async throws {
        let macs = try await groupAndNewcomer()
        let a = macs[0]
        let foreign = SyncPairingOffer.make(
            role: .join, vaultID: Data(repeating: 7, count: 16), deviceID: "mac-z",
            keys: SyncDeviceKeys.generate().publicKeys, now: time.now
        )
        a.controller.joinWithCode(foreign.payload)
        #expect(a.controller.flow == .failed(SyncCopy.codeForAnotherSync()))
    }

    // MARK: Flow A: what the shower checks

    @Test("flow A: an Allow sheet left open after the code ended seals nothing")
    func whenTheCodeEndsUnderAnOpenAllow_thenAllowSealsNothing() async throws {
        let macs = try await groupAndNewcomer("iphone-b")
        let (a, b) = (macs[0], macs[1])
        a.controller.showPairingCode()
        try b.controller.joinWithCode(payload(a))
        a.controller.refresh()
        let pending = try #require(a.controller.pendingJoin)
        a.controller.endPairingCode()
        a.controller.allow(pending)
        #expect(a.controller.flow == .codeExpired)
        let grant = layout.grants("mac-a").appendingPathComponent("iphone-b.pestogrant")
        #expect(!FileManager.default.fileExists(atPath: grant.path))
    }

    @Test("flow A: Don't Allow ends the code, so a second scanner gets nothing")
    func whenTheShowerDeclines_thenASecondScannerGetsNothing() async throws {
        let macs = try await groupAndNewcomer("iphone-b", "iphone-c")
        let (a, b, c) = (macs[0], macs[1], macs[2])
        a.controller.showPairingCode()
        let code = try payload(a)
        b.controller.joinWithCode(code)
        a.controller.refresh()
        try a.controller.deny(#require(a.controller.pendingJoin))
        c.controller.joinWithCode(code)
        a.controller.refresh()
        #expect(a.controller.pendingJoin == nil)
    }

    @Test("flow A: when two devices scan one code, neither comes back later as a word request")
    func whenTwoDevicesScannedOneCode_thenNeitherIsOfferedWords() async throws {
        let macs = try await groupAndNewcomer("iphone-b", "iphone-c")
        let (a, b, c) = (macs[0], macs[1], macs[2])
        a.controller.showPairingCode()
        let code = try payload(a)
        b.controller.joinWithCode(code)
        c.controller.joinWithCode(code)
        a.controller.refresh()
        #expect(a.controller.flow == .codeScannedTwice)
        a.controller.cancelFlow()
        b.controller.askAnotherMac()
        c.controller.askAnotherMac()
        a.controller.refresh()
        #expect(a.controller.pendingJoin == nil)
    }

    @Test("flow A: a tagged request made before the code was shown is not offered")
    func whenATaggedRequestPredatesTheCode_thenItIsNotOffered() async throws {
        let macs = try await groupAndNewcomer()
        let a = macs[0]
        a.controller.showPairingCode()
        let offer = try SyncPairingOffer.parse(payload(a))
        let approver = try #require(a.controller.identity).keys.publicKeys
        let joiner = SyncDeviceKeys.generate()
        var request = SyncJoinRequest(
            deviceID: "iphone-z", name: "iPhone", keys: joiner.publicKeys, vaultID: offer.vaultID,
            approverKeyID: approver.keyID,
            createdAt: time.now.addingTimeInterval(-SyncController.joinRequestClockSkew - 600)
        )
        request.pairingTag = SyncPairingTag.forRequest(request, approver: approver, offer: offer)
        try FileManager.default.createDirectory(at: layout.device("iphone-z"), withIntermediateDirectories: true)
        try request.signed(by: joiner).serialized().write(to: layout.joinRequest("iphone-z"))
        a.controller.refresh()
        #expect(a.controller.pendingJoin == nil)
    }

    @Test("a newcomer that takes a name already in the sync is flagged, in both flows")
    func whenTheNewcomerTakesAnExistingName_thenNameInUseIsSet() async throws {
        let macs = try await groupAndNewcomer("mac-b")
        let (a, b) = (macs[0], macs[1])
        let fake = SyncDeviceKeys.generate()
        try FileManager.default.createDirectory(at: layout.device("mac-x"), withIntermediateDirectories: true)
        try SyncPublicIdentity(deviceID: "mac-x", name: "mac-b’s Mac", keys: fake.publicKeys)
            .serialized(signedBy: fake).write(to: layout.identity("mac-x"))

        a.controller.showPairingCode()
        try b.controller.joinWithCode(payload(a))
        a.controller.refresh()
        #expect(try #require(a.controller.pendingJoin).nameInUse)

        a.controller.cancelFlow()
        b.controller.cancelFlow()
        b.controller.showPairingCode()
        try a.controller.joinWithCode(payload(b))
        #expect(a.controller.flow == .allowScanned(name: "mac-b’s Mac", nameInUse: true))
    }

    // MARK: Refusals and what a scan leaves behind

    @Test("scanning with sync off, or in a folder with no sync, says so")
    func whenThereIsNoSyncToPairWith_thenTheScanSaysSo() async throws {
        let macs = try await groupAndNewcomer("mac-b")
        let (a, b) = (macs[0], macs[1])
        b.controller.showPairingCode()
        let code = try payload(b)
        a.controller.pause()
        a.controller.joinWithCode(code)
        #expect(a.controller.flow == .failed(SyncCopy.pairingNeedsSyncOn()))
        a.controller.showPairingCode()
        #expect(a.controller.flow == .failed(SyncCopy.pairingNeedsSyncOn()))

        let empty = try SyncMac(name: "mac-e", folder: folder.appendingPathComponent("empty"), time: time)
        empty.controller.joinWithCode(code)
        #expect(empty.controller.flow == .failed(SyncCopy.noSyncHere()))
    }

    @Test("an expired scan is refused in place with its own sentence, and a refused scan never leaves a step behind")
    func whenAScanIsExpiredOrRefusedMidFlow_thenTheFlowIsNotLeftHalfway() async throws {
        let macs = try await groupAndNewcomer("iphone-b")
        let (a, b) = (macs[0], macs[1])
        a.controller.showPairingCode()
        let code = try payload(a)
        #expect(b.controller.scanPairingCode(code) == nil)
        #expect(b.controller.flow == .waitingForApproval(name: "mac-a’s Mac"))
        #expect(b.controller.scanPairingCode("not a code") == SyncCopy.notAPairingCode())
        #expect(b.controller.flow == .idle)

        time.advance(by: SyncPairingOffer.lifetime + SyncController.joinRequestClockSkew + 1)
        #expect(b.controller.scanPairingCode(code) == SyncCopy.scannedCodeExpired())
        #expect(b.controller.flow == .idle)
    }

    @Test("the History Lock ends a scanner's wait too")
    func whenTheLockEndsAWait_thenTheScannerStopsWaiting() async throws {
        let macs = try await groupAndNewcomer("iphone-b")
        let (a, b) = (macs[0], macs[1])
        a.controller.showPairingCode()
        try b.controller.joinWithCode(payload(a))
        b.controller.endPairingCode()
        #expect(b.controller.flow == .codeExpired)
        #expect(!FileManager.default.fileExists(atPath: layout.joinRequest("iphone-b").path))
    }

    @Test("an idle look never takes back a word request; only a code's own request is withdrawn")
    func whenAWordRequestWaits_thenAnIdleLookKeepsIt() async throws {
        let macs = try await groupAndNewcomer("iphone-b")
        let b = macs[1]
        b.controller.askAnotherMac()
        b.controller.refresh()
        #expect(FileManager.default.fileExists(atPath: layout.joinRequest("iphone-b").path))
    }

    @Test("a word request held back after a one-tap Allow is offered once that code's window ends")
    func whenTheUsedCodesWindowEnds_thenAHeldWordRequestIsOffered() async throws {
        let macs = try await groupAndNewcomer("iphone-b", "mac-c")
        let (a, b, c) = (macs[0], macs[1], macs[2])
        a.controller.showPairingCode()
        try b.controller.joinWithCode(payload(a))
        a.controller.refresh()
        try a.controller.allow(#require(a.controller.pendingJoin))
        c.controller.askAnotherMac()
        #expect(FileManager.default.fileExists(atPath: layout.joinRequest("mac-c").path))
        a.controller.refresh()
        #expect(a.controller.pendingJoin == nil)

        time.advance(by: SyncPairingOffer.lifetime + 1)
        a.controller.refresh()
        a.controller.refresh()
        #expect(a.controller.pendingJoin?.request.deviceID == "mac-c")
    }
}
