// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore

@Suite("Sync controller: when a pairing code ends (ADR 0121)", .serialized, .timeLimit(.minutes(1)))
@MainActor
final class SyncPairingCodeTimingTests: PairingCodeSuite {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("pesto-pair-time-\(UUID().uuidString)")
    let time = TimeBox()

    deinit {
        try? FileManager.default.removeItem(at: folder)
    }

    @Test("a code expires after five minutes on the device that shows it, and the scanner refuses a stale one")
    func whenFiveMinutesPass_thenTheCodeExpires() async throws {
        let macs = try await groupAndNewcomer("iphone-b")
        let (a, b) = (macs[0], macs[1])
        a.controller.showPairingCode()
        let code = try payload(a)
        time.advance(by: SyncPairingOffer.lifetime + 1)
        a.controller.refresh()
        #expect(a.controller.flow == .codeExpired)

        time.advance(by: SyncController.joinRequestClockSkew)
        b.controller.joinWithCode(code)
        #expect(b.controller.flow == .codeExpired)
    }

    @Test("flow B: a scanned code expires on the scanner too, so a late Allow seals nothing")
    func whenTheScannerWaitsPastTheCode_thenAllowSealsNothing() async throws {
        let macs = try await groupAndNewcomer("mac-b")
        let (a, b) = (macs[0], macs[1])
        b.controller.showPairingCode()
        try a.controller.joinWithCode(payload(b))
        time.advance(by: SyncPairingOffer.lifetime + SyncController.joinRequestClockSkew + 1)
        a.controller.allowScanned()
        #expect(a.controller.flow == .codeExpired)
        let grant = layout.grants("mac-a").appendingPathComponent("mac-b.pestogrant")
        #expect(!FileManager.default.fileExists(atPath: grant.path))
    }

    @Test("flow A: a scanner still waiting when the code runs out stops waiting and takes its request back")
    func whenTheScannerWaitsPastTheCode_thenItStopsWaiting() async throws {
        let macs = try await groupAndNewcomer("iphone-b")
        let (a, b) = (macs[0], macs[1])
        a.controller.showPairingCode()
        try b.controller.joinWithCode(payload(a))
        #expect(b.controller.flow == .waitingForApproval(name: "mac-a’s Mac"))
        time.advance(by: SyncPairingOffer.lifetime + SyncController.joinRequestClockSkew + 1)
        b.controller.refresh()
        #expect(b.controller.flow == .codeExpired)
        #expect(!FileManager.default.fileExists(atPath: layout.joinRequest("iphone-b").path))
    }

    @Test("a refused scan on a device that shows a code never leaves a code on screen with nothing behind it")
    func whenAScanIsRefusedWhileShowingACode_thenNoGhostCodeStays() async throws {
        let macs = try await groupAndNewcomer()
        let a = macs[0]
        a.controller.showPairingCode()
        #expect(a.controller.scanPairingCode("not a code") == SyncCopy.notAPairingCode(.mac))
        #expect(a.controller.flow == .idle)
    }

    @Test("flow B: a grant written before the code ran out is still collected on a later look")
    func whenTheGrantArrivesInTime_thenALateLookStillCollectsIt() async throws {
        let macs = try await groupAndNewcomer("mac-b")
        let (a, b) = (macs[0], macs[1])
        b.controller.showPairingCode()
        try a.controller.joinWithCode(payload(b))
        a.controller.allowScanned()
        time.advance(by: SyncPairingOffer.lifetime + 1)
        #expect(try await joined(b))
    }

    @Test("flow B: a code scanned near its end expires on the scanner by the expiry it states")
    func whenAScanComesLate_thenTheStatedExpiryEndsTheAllow() async throws {
        let macs = try await groupAndNewcomer("mac-b")
        let (a, b) = (macs[0], macs[1])
        b.controller.showPairingCode()
        let code = try payload(b)
        time.advance(by: SyncPairingOffer.lifetime + SyncController.joinRequestClockSkew - 10)
        a.controller.joinWithCode(code)
        #expect(a.controller.flow == .allowScanned(name: "mac-b’s Mac", nameInUse: false))
        time.advance(by: 20)
        a.controller.allowScanned()
        #expect(a.controller.flow == .codeExpired)
    }

    @Test("flow B: the scanner's own clock bounds its Allow to the code's lifetime after the scan")
    func whenTheLifetimeAfterTheScanPasses_thenTheAllowEnds() async throws {
        let macs = try await groupAndNewcomer("mac-b")
        let (a, b) = (macs[0], macs[1])
        b.controller.showPairingCode()
        try a.controller.joinWithCode(payload(b))
        time.advance(by: SyncPairingOffer.lifetime + 1)
        a.controller.allowScanned()
        #expect(a.controller.flow == .codeExpired)
    }

    @Test("ending the code for the History Lock clears it at once, shown or scanned, with no look at the folder")
    func whenTheLockEndsTheCode_thenItIsGoneWithoutARefresh() async throws {
        let macs = try await groupAndNewcomer("mac-b")
        let (a, b) = (macs[0], macs[1])
        b.controller.showPairingCode()
        try a.controller.joinWithCode(payload(b))
        a.controller.endPairingCode()
        b.controller.endPairingCode()
        #expect(a.controller.flow == .codeExpired && b.controller.flow == .codeExpired)
        #expect(!b.controller.showsCodeToJoin)
        a.controller.allowScanned()
        #expect(!FileManager.default
            .fileExists(atPath: layout.grants("mac-a").appendingPathComponent("mac-b.pestogrant").path))
    }

    @Test("a code that expired cannot be allowed by code, even if its request arrives late")
    func whenTheCodeExpiredBeforeTheRequest_thenNoOneTapAllow() async throws {
        let macs = try await groupAndNewcomer("iphone-b")
        let (a, b) = (macs[0], macs[1])
        a.controller.showPairingCode()
        try b.controller.joinWithCode(payload(a))
        time.advance(by: SyncPairingOffer.lifetime + 1)
        a.controller.refresh()
        #expect(a.controller.pendingJoin?.byCode != true)
    }

    @Test("the History Lock ends a code that is showing")
    func whenTheHistoryLocks_thenTheCodeEnds() async throws {
        let macs = try await groupAndNewcomer("iphone-b")
        let (a, b) = (macs[0], macs[1])
        a.controller.showPairingCode()
        let code = try payload(a)
        a.lock.isOn = true
        a.controller.refresh()
        #expect(a.controller.flow == .codeExpired)
        a.lock.isOn = false
        b.controller.joinWithCode(code)
        a.controller.refresh()
        #expect(a.controller.pendingJoin?.byCode != true)
    }
}
