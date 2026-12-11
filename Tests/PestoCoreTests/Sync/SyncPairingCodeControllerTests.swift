// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore

@Suite("Sync controller: pairing by a scanned code (ADR 0121)", .serialized, .timeLimit(.minutes(1)))
@MainActor
final class SyncPairingCodeControllerTests: PairingCodeSuite {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("pesto-pair-code-\(UUID().uuidString)")
    let time = TimeBox()

    deinit {
        try? FileManager.default.removeItem(at: folder)
    }

    // MARK: Flow A: the device in the group shows, the newcomer scans

    @Test("flow A: the newcomer scans, the shower allows with one tap and no words, and the key arrives")
    func whenTheNewcomerScans_thenOneTapGivesItTheKey() async throws {
        let macs = try await groupAndNewcomer("iphone-b")
        let (a, b) = (macs[0], macs[1])
        a.controller.showPairingCode()
        try b.controller.joinWithCode(payload(a))
        #expect(b.controller.flow == .waitingForApproval(name: "mac-a’s Mac"))

        a.controller.refresh()
        let pending = try #require(a.controller.pendingJoin)
        #expect(pending.byCode && pending.words.isEmpty && !pending.nameInUse)
        a.controller.allow(pending)
        #expect(a.controller.flow == .idle)
        #expect(try await joined(b))
    }

    @Test("flow A: a request whose keys the provider swapped does not reach the one-tap allow")
    func whenTheProviderSwapsTheJoinersKeys_thenNothingIsAllowedByCode() async throws {
        let macs = try await groupAndNewcomer("iphone-b")
        let (a, b) = (macs[0], macs[1])
        a.controller.showPairingCode()
        try b.controller.joinWithCode(payload(a))
        let real = try SyncJoinRequest.parse(#require(SyncSmallFile.read(layout.joinRequest("iphone-b"))))
        let thief = SyncDeviceKeys.generate()
        var forged = real
        forged.keys = thief.publicKeys
        try forged.signed(by: thief).serialized().write(to: layout.joinRequest("iphone-b"))

        a.controller.refresh()
        #expect(a.controller.pendingJoin == nil)
    }

    @Test("flow A: a tag made under an earlier code is refused under the next one")
    func whenATagComesFromAnEarlierCode_thenTheNewCodeIgnoresIt() async throws {
        let macs = try await groupAndNewcomer("iphone-b")
        let (a, b) = (macs[0], macs[1])
        a.controller.showPairingCode()
        let first = try payload(a)
        a.controller.cancelFlow()
        a.controller.showPairingCode()
        #expect(try payload(a) != first)
        b.controller.joinWithCode(first)

        a.controller.refresh()
        #expect(a.controller.pendingJoin == nil)
    }

    @Test("flow A: an untagged request while a code shows takes the word flow, never the one tap")
    func whenARequestIsUntagged_thenItNeedsTheWords() async throws {
        let macs = try await groupAndNewcomer("iphone-b")
        let (a, b) = (macs[0], macs[1])
        a.controller.showPairingCode()
        b.controller.askAnotherMac()

        a.controller.refresh()
        let pending = try #require(a.controller.pendingJoin)
        #expect(!pending.byCode && pending.words.count == SyncPairingCode.wordCount)
    }

    @Test("flow A: when two devices scan one code, neither is allowed and the code ends")
    func whenTwoDevicesScanOneCode_thenNeitherIsAllowed() async throws {
        let macs = try await groupAndNewcomer("iphone-b", "iphone-c")
        let (a, b, c) = (macs[0], macs[1], macs[2])
        a.controller.showPairingCode()
        let code = try payload(a)
        b.controller.joinWithCode(code)
        c.controller.joinWithCode(code)

        a.controller.refresh()
        #expect(a.controller.pendingJoin == nil)
        #expect(a.controller.flow == .codeScannedTwice)
        a.controller.refresh()
        #expect(a.controller.pendingJoin == nil, "neither comes back as a word request")
    }

    @Test("flow A: a second device after Allow takes back the grant the first has not collected")
    func whenASecondDeviceArrivesAfterAllow_thenTheUncollectedGrantIsWithdrawn() async throws {
        let macs = try await groupAndNewcomer("iphone-b", "iphone-c")
        let (a, b, c) = (macs[0], macs[1], macs[2])
        a.controller.showPairingCode()
        let code = try payload(a)
        b.controller.joinWithCode(code)
        a.controller.refresh()
        try a.controller.allow(#require(a.controller.pendingJoin))
        c.controller.joinWithCode(code)

        a.controller.refresh()
        #expect(a.controller.flow == .codeScannedTwice)
        #expect(!FileManager.default.fileExists(
            atPath: layout.grants("mac-a").appendingPathComponent("iphone-b.pestogrant").path
        ))
        #expect(try await !joined(b))
    }

    @Test("flow A: the scanner refuses a code when the folder's identity for that device has other keys")
    func whenTheProviderReplacesTheShowersIdentity_thenTheScanIsRefused() async throws {
        let macs = try await groupAndNewcomer("iphone-b")
        let (a, b) = (macs[0], macs[1])
        a.controller.showPairingCode()
        let impostor = SyncDeviceKeys.generate()
        try SyncPublicIdentity(deviceID: "mac-a", name: "mac-a’s Mac", keys: impostor.publicKeys)
            .serialized(signedBy: impostor).write(to: layout.identity("mac-a"))

        try b.controller.joinWithCode(payload(a))
        #expect(b.controller.flow == .failed(SyncCopy.codeDeviceNotFound()))
        #expect(!FileManager.default.fileExists(atPath: layout.joinRequest("iphone-b").path))
    }

    @Test("flow A: twenty planted requests with bad tags do not hide the real one")
    func whenManyBadTagsArePlanted_thenTheRealRequestStillArrives() async throws {
        let macs = try await groupAndNewcomer("iphone-b")
        let (a, b) = (macs[0], macs[1])
        a.controller.showPairingCode()
        let approverKeys = try #require(try KeychainDeviceKeyStore(secrets: a.secrets).deviceKeys()).publicKeys
        for index in 0..<20 {
            let keys = SyncDeviceKeys.generate()
            var planted = SyncJoinRequest(
                deviceID: "0000-\(index)", name: "MacBook Air", keys: keys.publicKeys, vaultID: Data(count: 16),
                approverKeyID: approverKeys.keyID, createdAt: time.now
            )
            planted.pairingTag = Data(repeating: UInt8(index), count: 32).base64EncodedString()
            try FileManager.default.createDirectory(
                at: layout.device(planted.deviceID),
                withIntermediateDirectories: true
            )
            try planted.signed(by: keys).serialized().write(to: layout.joinRequest(planted.deviceID))
        }
        try b.controller.joinWithCode(payload(a))

        a.controller.refresh()
        let pending = try #require(a.controller.pendingJoin)
        #expect(pending.byCode && pending.request.deviceID == "iphone-b")
    }

    @Test("flow A: iCloud's duplicate of a request, beside it or in a copied folder, is one device, not two")
    func whenICloudDuplicatesTheRequest_thenItIsStillOneDevice() async throws {
        let macs = try await groupAndNewcomer("iphone-b")
        let (a, b) = (macs[0], macs[1])
        a.controller.showPairingCode()
        try b.controller.joinWithCode(payload(a))
        let request = layout.joinRequest("iphone-b")
        try FileManager.default.copyItem(
            at: request, to: request.deletingLastPathComponent().appendingPathComponent("join 2.pestojoin")
        )
        try FileManager.default.copyItem(at: layout.device("iphone-b"), to: layout.device("iphone-b 2"))

        a.controller.refresh()
        let pending = try #require(a.controller.pendingJoin)
        #expect(pending.byCode && pending.request.deviceID == "iphone-b")
        a.controller.allow(pending)
        #expect(a.controller.flow == .idle)
        #expect(try await joined(b))
    }

    @Test("flow A: Don’t Allow on a scanned request ends the code, so it cannot be used again")
    func whenTheShowerDeclines_thenTheCodeEnds() async throws {
        let macs = try await groupAndNewcomer("iphone-b")
        let (a, b) = (macs[0], macs[1])
        a.controller.showPairingCode()
        #expect(!a.controller.showsCodeToJoin)
        try b.controller.joinWithCode(payload(a))
        a.controller.refresh()
        try a.controller.deny(#require(a.controller.pendingJoin))
        #expect(a.controller.flow == .idle && a.controller.pendingJoin == nil)
        a.controller.refresh()
        #expect(a.controller.pendingJoin == nil)
    }

    @Test("flow A: a scanner that cancels takes its tagged request back, so nothing is allowed by code")
    func whenTheScannerCancels_thenItsRequestGoes() async throws {
        let macs = try await groupAndNewcomer("iphone-b")
        let (a, b) = (macs[0], macs[1])
        a.controller.showPairingCode()
        let code = try payload(a)
        b.controller.joinWithCode(code)
        b.controller.cancelFlow()
        #expect(!FileManager.default.fileExists(atPath: layout.joinRequest("iphone-b").path))
        a.controller.refresh()
        #expect(a.controller.pendingJoin == nil)
    }

    @Test("flow A: after the scanner is killed, its relaunch takes back the tagged request it can no longer finish")
    func whenTheScannerRelaunches_thenTheOrphanedRequestGoes() async throws {
        let macs = try await groupAndNewcomer("iphone-b")
        let (a, b) = (macs[0], macs[1])
        a.controller.showPairingCode()
        let code = try payload(a)
        b.controller.joinWithCode(code)
        let relaunched = b.relaunchedAfterKill()
        await relaunched.turnOn()
        relaunched.refresh()
        #expect(!FileManager.default.fileExists(atPath: layout.joinRequest("iphone-b").path))
    }

    // MARK: Flow B: the device that needs the key shows, a device in the group scans

    @Test("flow B: a device in the group scans, allows, and the newcomer opens the tagged grant")
    func whenTheGroupDeviceScans_thenTheNewcomerGetsTheKey() async throws {
        let macs = try await groupAndNewcomer("mac-b")
        let (a, b) = (macs[0], macs[1])
        b.controller.showPairingCode()
        try a.controller.joinWithCode(payload(b))
        #expect(a.controller.flow == .allowScanned(name: "mac-b’s Mac", nameInUse: false))
        a.controller.allowScanned()
        #expect(a.controller.flow == .idle)

        #expect(try await joined(b))
        #expect(!FileManager.default.fileExists(atPath: layout.joinRequest("mac-b").path), "the request is gone")
    }

    @Test("flow B: the wildcard request is never offered to the word flow")
    func whenTheNewcomerShowsACode_thenNoDeviceSeesAWordRequest() async throws {
        let macs = try await groupAndNewcomer("mac-b")
        let (a, b) = (macs[0], macs[1])
        b.controller.showPairingCode()
        a.controller.refresh()
        #expect(a.controller.pendingJoin == nil)
    }

    @Test("flow B: a grant planted by the provider, untagged or tagged under another code, is never opened")
    func whenTheProviderPlantsAGrant_thenTheNewcomerIgnoresIt() async throws {
        let macs = try await groupAndNewcomer("mac-b")
        let b = macs[1]
        b.controller.showPairingCode()
        let request = try SyncJoinRequest.parse(#require(SyncSmallFile.read(layout.joinRequest("mac-b"))))
        let provider = SyncDeviceKeys.generate()
        let vaultID = try #require(Data(hexString: request.vaultID))
        let otherCode = SyncPairingOffer.make(
            role: .join, vaultID: vaultID, deviceID: "mac-b", keys: request.keys, now: time.now
        )
        // The provider's own group under the same id, newer, so a grant for it would open and be accepted.
        let providerKey = SyncKey.generate()
        let plantedVault = SyncVault.create(vaultID: vaultID, epoch: 2, syncKey: providerKey, creator: provider)
        try plantedVault.serialized(signedBy: provider).write(to: layout.vault(epoch: 2))
        for (index, tag) in [nil, otherCode].enumerated() {
            let grant = try SyncGrant.seal(
                key: providerKey, vaultID: vaultID, epoch: 2, to: request, approver: provider, pairing: tag
            )
            let dir = layout.grants("planted-\(index)")
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(
                at: layout.device("planted-\(index)"),
                withIntermediateDirectories: true
            )
            try grant.serialized().write(to: dir.appendingPathComponent("mac-b.pestogrant"))
        }

        #expect(try await !joined(b))
        if case .showingCode = b.controller.flow {} else { Issue.record("still showing, got \(b.controller.flow)") }
    }

    @Test("flow B: cancelling the code removes the request it wrote")
    func whenTheNewcomerCancels_thenItsRequestGoes() async throws {
        let macs = try await groupAndNewcomer("mac-b")
        let b = macs[1]
        b.controller.showPairingCode()
        #expect(FileManager.default.fileExists(atPath: layout.joinRequest("mac-b").path))
        b.controller.cancelFlow()
        #expect(!FileManager.default.fileExists(atPath: layout.joinRequest("mac-b").path))
    }

    // MARK: The code itself

    @Test("flow A: after a one-tap Allow, a word request in the same moment is held back")
    func whenAWordRequestFollowsAnAllowByCode_thenItIsHeldBack() async throws {
        let macs = try await groupAndNewcomer("iphone-b", "mac-c")
        let (a, b, c) = (macs[0], macs[1], macs[2])
        a.controller.showPairingCode()
        try b.controller.joinWithCode(payload(a))
        a.controller.refresh()
        try a.controller.allow(#require(a.controller.pendingJoin))
        c.controller.askAnotherMac()
        a.controller.refresh()
        #expect(a.controller.pendingJoin == nil)
    }

    @Test("flow A: a tagged request with no code behind it is never offered as a word request")
    func whenATaggedRequestOutlivesItsCode_thenNoWordsAreOffered() async throws {
        let macs = try await groupAndNewcomer("iphone-b")
        let (a, b) = (macs[0], macs[1])
        a.controller.showPairingCode()
        try b.controller.joinWithCode(payload(a))
        let relaunched = a.relaunchedAfterKill()
        await relaunched.turnOn()
        relaunched.refresh()
        #expect(relaunched.pendingJoin == nil)
    }

    @Test("scanning refuses the wrong things with a sentence: another sync, a device already in, a foreign code")
    func whenTheCodeDoesNotFit_thenTheScannerSaysWhy() async throws {
        let macs = try await groupAndNewcomer("iphone-b", "mac-c")
        let (a, b, c) = (macs[0], macs[1], macs[2])
        _ = a
        let foreign = SyncPairingOffer.make(
            role: .approve, vaultID: Data(repeating: 9, count: 16), deviceID: "mac-a",
            keys: SyncDeviceKeys.generate().publicKeys, now: time.now
        )
        b.controller.joinWithCode(foreign.payload)
        #expect(b.controller.flow == .failed(SyncCopy.codeForAnotherSync()))

        b.controller.joinWithCode("https://apps.apple.com/app/pesto")
        #expect(b.controller.flow == .failed(SyncCopy.notAPairingCode()))
        b.controller.joinWithCode("PESTO-PAIR:2:AAAA")
        #expect(b.controller.flow == .failed(SyncCopy.codeFromNewerPesto()))

        c.controller.showPairingCode()
        try b.controller.joinWithCode(payload(c))
        #expect(b.controller.flow == .failed(SyncCopy.bothNeedTheKey()))

        a.controller.showPairingCode()
        let groupCode = try payload(a)
        a.controller.joinWithCode(groupCode)
        #expect(a.controller.flow == .failed(SyncCopy.alreadyInSync()))
    }

    @Test("nothing about a code is written to the folder or the preferences")
    func whenACodeIsShownAndUsed_thenItsSecretIsNowhereOnDisk() async throws {
        let macs = try await groupAndNewcomer("iphone-b")
        let (a, b) = (macs[0], macs[1])
        a.controller.showPairingCode()
        let offer = try SyncPairingOffer.parse(payload(a))
        b.controller.joinWithCode(offer.payload)
        a.controller.refresh()
        try a.controller.allow(#require(a.controller.pendingJoin))
        _ = try await joined(b)

        let secretHex = offer.secret.hexString
        let files = try #require(FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil))
            .allObjects.compactMap { $0 as? URL }
        for url in files {
            guard let data = try? Data(contentsOf: url) else { continue }
            #expect(data.range(of: offer.secret) == nil, "\(url.lastPathComponent)")
            let text = String(bytes: data, encoding: .utf8) ?? ""
            #expect(!text.contains(offer.payload) && !text.contains(secretHex))
        }
        for mac in macs {
            let stored = mac.defaults.dictionaryRepresentation().description
            #expect(!stored.contains(offer.payload) && !stored.contains(secretHex))
        }
    }
}
