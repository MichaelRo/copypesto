// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation
import Security
import Testing
@testable import PestoCore

@Suite("Before macOS asks for the history's key")
struct KeyApprovalTests {
    private static let accesses: [HistoryKeyAccess] = [
        .ready, .absent, .needsApproval, .locked, .unavailable(errSecNotAvailable)
    ]

    @Test("what a silent look finds", arguments: [
        (KeyPresence.present, errSecSuccess, true, HistoryKeyAccess.ready),
        (.present, errSecAuthFailed, true, .needsApproval),
        (.present, errSecInteractionNotAllowed, true, .needsApproval),
        (.present, errSecAuthFailed, false, .locked),
        (.present, errSecInteractionNotAllowed, false, .locked),
        (.present, errSecItemNotFound, true, .absent),
        (.present, errSecIO, true, .unavailable(errSecIO)),
        (.absent, errSecSuccess, true, .absent),
        (.absent, errSecSuccess, false, .locked),
        (.unavailable(errSecNotAvailable), errSecSuccess, true, .unavailable(errSecNotAvailable))
    ])
    func whenLookedAtSilently_thenAccess(
        presence: KeyPresence, status: OSStatus, unlocked: Bool, expected: HistoryKeyAccess
    ) {
        #expect(HistoryKeyAccess.judge(
            presence: presence, silentRead: { status }, isUnlocked: { unlocked }
        ) == expected)
    }

    @Test("no key data is read when there is no key")
    func whenAbsent_thenNothingIsRead() {
        var reads = 0
        _ = HistoryKeyAccess.judge(presence: .absent, silentRead: { reads += 1
            return errSecSuccess
        }, isUnlocked: { true })

        #expect(reads == 0)
    }

    @Test("a locked keychain is not read: macOS would take the failed try as a no and never offer to unlock it")
    func whenLocked_thenNothingIsRead() {
        var reads = 0
        let access = HistoryKeyAccess.judge(presence: .present, silentRead: { reads += 1
            return errSecAuthFailed
        }, isUnlocked: { false })

        #expect(access == .locked)
        #expect(reads == 0)
    }

    @Test("the key in use is the highest number stored, and a new one never reuses a name")
    func whenSeveralKeysAreStored_thenTheNewestIsUsed() {
        let first = AppIdentity.blobKeyAccount
        let other = "\(AppIdentity.bundleID).backupKey"

        #expect(HistoryKeyAccount.newest(in: []) == first)
        #expect(HistoryKeyAccount.newest(in: [other, first]) == first)
        #expect(HistoryKeyAccount.newest(in: ["\(first).10", "\(first).9", first]) == "\(first).10")
        #expect(HistoryKeyAccount.newest(in: [first, "\(first).x", "\(first).0"]) == first)
        #expect(HistoryKeyAccount.earlier(than: "\(first).3", in: [first, "\(first).2", "\(first).3", other])
            == [first, "\(first).2"])
        #expect(HistoryKeyAccount.next(after: []) == "\(first).2")
        #expect(HistoryKeyAccount.next(after: [first]) == "\(first).2")
        #expect(HistoryKeyAccount.next(after: [first, "\(first).2"]) == "\(first).3")
    }

    @Test("a key that was refused never leads to an offer to delete the history")
    func whenTheKeyIsRefused_thenTheHistoryIsNotLost() {
        for canary in [nil, false, true] as [Bool?] {
            #expect(KeyStartupDecision.evaluate(
                presence: .present, encryptedRowCount: 500, keyReads: false, canaryOpens: canary
            ) == .keychainUnavailable)
        }
    }

    private enum Event: CaseIterable {
        case press, look, always, once, refused, unlockEnded, goOn
    }

    private func after(_ event: Event, _ access: HistoryKeyAccess, _ approval: KeyApproval) -> KeyApproval {
        var next = approval
        switch event {
        case .press: checkPress(approval, &next, access)
        case .look: next.observe(access)
        case .always: next.answered(.always)
        case .once: next.answered(.once)
        case .refused: next.answered(.refused)
        case .unlockEnded: next.unlockEnded(access)
        case .goOn: next.goOn()
        }
        if event != .press {
            #expect(next.stage != .asking || approval.stage == .asking)
            #expect(next.stage != .unlocking || approval.stage == .unlocking)
        }
        return next
    }

    private func checkPress(_ approval: KeyApproval, _ next: inout KeyApproval, _ access: HistoryKeyAccess) {
        let question = next.next(access)
        let isBusy = [.asking, .unlocking, .openForNow, .done].contains(approval.stage)
        let expected: KeyApproval.Question? = switch access {
        case .needsApproval where !isBusy: .key
        case .locked where !isBusy: .unlock
        default: nil
        }
        #expect(question == expected)
    }

    @Test("every order of five events asks macOS only on a press, and once for each press")
    func whenAnyShortOrderOfEvents_thenOnlyAPressAsks() {
        var walked = 0
        func walk(_ approval: KeyApproval, _ depth: Int) {
            guard depth > 0 else { return }
            for event in Event.allCases {
                for access in Self.accesses {
                    walked += 1
                    let next = after(event, access, approval)
                    if approval.stage == .done { #expect(next.stage == .done) }
                    if next.stage != approval.stage { walk(next, depth - 1) }
                }
            }
        }
        for access in Self.accesses {
            walk(KeyApproval(access), 5)
        }
        #expect(walked > 5000)
    }

    @Test("a no can always be answered again")
    func whenRefused_thenTryAgainAsksAgain() {
        var approval = KeyApproval(.needsApproval)
        for _ in 0..<3 {
            #expect(approval.next(.needsApproval) == .key)
            approval.answered(.refused)
            #expect(approval.stage == .refused)
        }
    }

    @Test("an unlock that was cancelled says so and can be tried again, also when the keychain locks after a no")
    func whenTheUnlockIsCancelled_thenItCanBeTriedAgain() {
        var approval = KeyApproval(.locked)
        for _ in 0..<3 {
            #expect(approval.next(.locked) == .unlock)
            approval.unlockEnded(.locked)
            approval.observe(.locked)
            #expect(approval.stage == .stillLocked)
        }

        var refused = KeyApproval(.needsApproval)
        _ = refused.next(.needsApproval)
        refused.answered(.refused)
        refused.observe(.needsApproval)
        #expect(refused.stage == .refused)
        refused.observe(.locked)
        #expect(refused.stage == .locked)
    }

    @Test("a key stored again as Pesto's own is used only once it reads back the same")
    func whenStoredAgain_thenReadBackFirst() {
        let key = SymmetricKey(size: .bits256)
        var added: Data?

        #expect(BlobEncryption.keeps(key, add: { added = $0
            return errSecSuccess
        }, load: { added.map { SymmetricKey(data: $0) } }))
        #expect(!BlobEncryption.keeps(key, add: { _ in errSecDuplicateItem }, load: { key }))
        #expect(!BlobEncryption.keeps(key, add: { _ in errSecSuccess }, load: { SymmetricKey(size: .bits256) }))
        #expect(!BlobEncryption.keeps(key, add: { _ in errSecSuccess }, load: { nil }))
    }

    @Test("an unlocked keychain may still want a yes for the key, and that is a second press")
    func whenUnlockedByAnotherSignature_thenAsksAgainOnlyOnAPress() {
        var approval = KeyApproval(.locked)

        #expect(approval.next(.locked) == .unlock)
        approval.unlockEnded(.needsApproval)
        #expect(approval.stage == .willAsk)
        #expect(approval.next(.needsApproval) == .key)
    }

    @Test("only the keys of features that are on are asked about")
    func whenAFeatureIsOff_thenItsKeyIsLeftAlone() {
        let id = AppIdentity.bundleID
        let stored = [
            "\(id).blobKey",
            "\(id).backupKey",
            "\(id).deviceID",
            "\(id).syncDeviceKeys",
            "\(id).syncKey.ab.1"
        ]

        #expect(HistoryKeychain.accountsInUse(stored: stored, hasDeviceID: true, backsUp: false, syncs: false).isEmpty)
        #expect(HistoryKeychain.accountsInUse(stored: stored, hasDeviceID: false, backsUp: false, syncs: false).isEmpty)
        #expect(HistoryKeychain.accountsInUse(stored: stored, hasDeviceID: false, backsUp: true, syncs: false)
            == ["\(id).backupKey", "\(id).deviceID"])
        #expect(HistoryKeychain.accountsInUse(stored: stored, hasDeviceID: true, backsUp: false, syncs: true)
            == ["\(id).syncDeviceKeys", "\(id).syncKey.ab.1"])
    }
}

@Suite("Moving the key from the old bundle ID")
struct LegacyKeyMoveTests {
    private final class Secrets: SecretStoring, @unchecked Sendable {
        var items: [String: Data] = [:]
        var readServices: [String] = []

        func read(service: String, account: String) throws -> Data? {
            readServices.append(service)
            return items["\(service)/\(account)"]
        }

        func write(_ data: Data, service: String, account: String) throws {
            items["\(service)/\(account)"] = data
        }

        func delete(service: String, account: String) {
            items["\(service)/\(account)"] = nil
        }

        func holds(service: String, account: String) throws -> Bool {
            items["\(service)/\(account)"] != nil
        }
    }

    @Test("a current key is seen by name and never read, because reading is what makes macOS ask")
    func whenTheKeyIsCurrent_thenItIsNotRead() {
        let secrets = Secrets()
        secrets.items["\(AppIdentity.keychainService)/\(AppIdentity.blobKeyAccount)"] = Data([1])

        #expect(LegacyKeyMove(secrets: secrets).run(keepsOld: false) == .alreadyCurrent)
        #expect(secrets.readServices.isEmpty)
    }

    @Test("the old key is kept until its history has moved")
    func whenTheHistoryDidNotMove_thenTheOldKeyStays() {
        let old = "\(AppIdentity.legacyKeychainService)/\(AppIdentity.legacyBlobKeyAccount)"
        let secrets = Secrets()
        secrets.items[old] = Data([1])

        #expect(LegacyKeyMove(secrets: secrets).run(keepsOld: true) == .movedKeepingOld)
        #expect(secrets.items[old] == Data([1]))
        #expect(secrets.items["\(AppIdentity.keychainService)/\(AppIdentity.blobKeyAccount)"] == Data([1]))
    }
}
