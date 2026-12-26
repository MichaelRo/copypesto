// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation
import Security
import Testing
@testable import PestoCore

@Suite("Which stored key is the history's, and how it is replaced")
struct HistoryKeyVaultTests {
    private static let first = AppIdentity.blobKeyAccount
    private static let second = "\(AppIdentity.blobKeyAccount).2"
    private static let third = "\(AppIdentity.blobKeyAccount).3"

    private let mine = SymmetricKey(size: .bits256)
    private let other = SymmetricKey(size: .bits256)

    private func sample(_ key: SymmetricKey) throws -> HistoryKeySample {
        let associated = Data("item".utf8)
        let envelope = try BlobEncryptionWithKey(key: key).encrypt(Data("basil".utf8), associatedData: associated)
        return HistoryKeySample(rows: [.init(envelope: envelope, associatedData: associated)])
    }

    private func launched(_ mac: FakeKeyItems) -> HistoryKeyVault {
        let vault = HistoryKeyVault(items: mac.items)
        vault.waitForSettling()
        return vault
    }

    @Test("the key that opens the history is used, whatever its name and whatever is stored above it")
    func whenANewerKeyOpensNothing_thenTheRightOneIsUsed() throws {
        let mac = FakeKeyItems([Self.first: .open(mine), Self.second: .open(other), Self.third: .closed(other)])
        let vault = launched(mac)

        #expect(try vault.access(sample: sample(mine)) == .ready)
        #expect(try vault.key(minting: true) == mine)
        #expect(mac.asked.isEmpty)
    }

    @Test("until the keys were compared with the history none is used and none is made")
    func whenNotSettled_thenNoKeyIsReadOrMade() throws {
        for stored in [[:], [Self.first: FakeKeyItems.Item.open(other)]] {
            let mac = FakeKeyItems(stored)
            let vault = launched(mac)
            vault.setMintingLocked(true)

            #expect(throws: BlobEncryption.Error.keyMissing) { try vault.key(minting: true) }
            #expect(throws: BlobEncryption.Error.keyMissing) { try vault.key(minting: false) }
            #expect(mac.names == stored.keys.sorted())
        }
    }

    @Test("reading never makes a key; the first write on a new install does")
    func whenReading_thenNoKeyIsMade() throws {
        let mac = FakeKeyItems([:])
        let vault = launched(mac)
        #expect(vault.access(sample: .none) == .absent)
        vault.setMintingLocked(false)

        #expect(throws: BlobEncryption.Error.keyMissing) { try vault.key(minting: false) }
        #expect(mac.names.isEmpty)
        let made = try vault.key(minting: true)
        #expect(mac.key(Self.first) == made)
    }

    @Test("a Keychain that cannot list its names is unavailable, and the next look finds the key")
    func whenTheListFails_thenNothingIsDecided() throws {
        let mac = FakeKeyItems([Self.first: .closed(other), Self.second: .open(mine)])
        let vault = launched(mac)
        mac.listStatus = errSecIO

        #expect(try vault.access(sample: sample(mine)) == .unavailable(errSecIO))
        #expect(try vault.ask(sample: sample(mine)) == .refused)
        #expect(mac.asked.isEmpty)
        mac.listStatus = errSecSuccess
        #expect(try vault.access(sample: sample(mine)) == .ready)
        #expect(try vault.key(minting: false) == mine)
    }

    @Test("a locked keychain is not touched")
    func whenLocked_thenNothingIsRead() throws {
        let mac = FakeKeyItems([Self.first: .open(mine)])
        mac.isUnlocked = false

        #expect(try launched(mac).access(sample: sample(mine)) == .locked)
        #expect(mac.reads == 0)
    }

    @Test("a yes for this time only is made to last: the same key is stored as an item of Pesto's own")
    func whenAllowedOnce_thenStoredAsOwn() throws {
        let mac = FakeKeyItems([Self.first: .closed(mine)])
        let vault = launched(mac)

        #expect(try vault.access(sample: sample(mine)) == .needsApproval)
        #expect(try vault.ask(sample: sample(mine)) == .always)
        #expect(mac.key(Self.second) == mine)
        #expect(try launched(mac).access(sample: sample(mine)) == .ready)
    }

    @Test("Always Allow stores nothing again, and a copy that cannot be stored is a yes for now")
    func whenAllowed_thenACopyOnlyWhenNeeded() throws {
        let always = FakeKeyItems([Self.first: .closed(mine)], answer: .always)
        #expect(try launched(always).ask(sample: sample(mine)) == .always)
        #expect(always.names == [Self.first])

        let full = FakeKeyItems([Self.first: .closed(mine)])
        full.addStatus = errSecIO
        let vault = launched(full)
        #expect(try vault.ask(sample: sample(mine)) == .once)
        #expect(try vault.key(minting: false) == mine)
    }

    @Test("an allowed key that opens nothing is not stored again, not asked about twice, and the next one is tried")
    func whenTheAllowedKeyIsWrong_thenTheNextIsAsked() throws {
        let mac = FakeKeyItems([Self.first: .closed(mine), Self.second: .closed(other)])
        #expect(try launched(mac).ask(sample: sample(mine)) == .always)
        #expect(mac.asked == [Self.second, Self.first])
        #expect(mac.key(Self.third) == mine)

        let lost = FakeKeyItems([Self.first: .closed(other)])
        let vault = launched(lost)
        #expect(try vault.ask(sample: sample(mine)) == .always)
        #expect(try vault.access(sample: sample(mine)) == .opensNothing)
        #expect(lost.names == [Self.first])
        #expect(throws: BlobEncryption.Error.keyMissing) { try vault.key(minting: true) }
    }

    @Test("another app's item under a key's name does not stand in the way, whichever yes it gets")
    func whenAClosedItemIsNoKey_thenTheNextIsAsked() throws {
        for answer in [FakeKeyItems.Answer.once, .always] {
            let mac = FakeKeyItems([Self.first: .closed(mine), Self.third: .closedJunk], answer: answer)
            let vault = launched(mac)

            #expect(try vault.ask(sample: sample(mine)) == .always)
            #expect(mac.asked == [Self.third, Self.first])
            #expect(try vault.key(minting: false) == mine)
        }
    }

    @Test("a no ends the questions, nothing is stored, and the key can be asked for again")
    func whenRefused_thenItCanBeAskedAgain() throws {
        let mac = FakeKeyItems([Self.first: .closed(mine), Self.second: .closed(other)], answer: .refused)
        let vault = launched(mac)

        #expect(try vault.ask(sample: sample(mine)) == .refused)
        #expect(mac.asked == [Self.second])
        #expect(mac.names == [Self.first, Self.second])
        #expect(try vault.access(sample: sample(mine)) == .needsApproval)
        mac.answer = .once
        #expect(try vault.ask(sample: sample(mine)) == .always)
    }

    @Test("the key of the old bundle ID is found last, and kept under the new one")
    func whenOnlyTheOldBundleHasTheKey_thenItIsStoredAgain() throws {
        for item in [FakeKeyItems.Item.open(mine), .closed(mine)] {
            let mac = FakeKeyItems([:], legacy: item)
            let vault = launched(mac)

            #expect(try vault.ask(sample: sample(mine)) == .always)
            #expect(try vault.key(minting: false) == mine)
            #expect(mac.key(Self.first) == mine)
        }
    }

    @Test("a history given up starts with a new key, never with one of the stored ones")
    func whenStartingOver_thenNoStoredKeyIsUsed() throws {
        let mac = FakeKeyItems([Self.first: .open(other)])
        let vault = launched(mac)
        #expect(try vault.access(sample: sample(mine)) == .opensNothing)

        try vault.startOver()
        #expect(vault.access(sample: .none) == .absent)
        let new = try vault.key(minting: true)

        #expect(new != other)
        #expect(mac.key(Self.first) == other)
        #expect(mac.key(Self.second) == new)
        #expect(launched(mac).access(sample: .none) == .ready)
    }

    @Test("Clear Everything replaces the key in every item that may hold the old one")
    func whenRotated_thenNoItemHoldsTheRetiredKey() throws {
        let mac = FakeKeyItems(
            [Self.first: .open(mine), Self.second: .open(mine), Self.third: .open(mine)], legacy: .open(mine)
        )
        let vault = launched(mac)
        _ = try vault.access(sample: sample(mine))

        try vault.rotate()

        let new = try vault.key(minting: false)
        #expect(new != mine)
        #expect(mac.keys == [new, new, new])
        #expect(!mac.hasLegacy)
    }

    @Test("an old item macOS will not let Pesto change is outranked, so an empty history never picks it")
    func whenANewerItemIsRefused_thenTheNewKeyGetsANameAboveIt() throws {
        let mac = FakeKeyItems([Self.first: .open(mine), Self.second: .foreign(other)])
        let vault = launched(mac)
        _ = try vault.access(sample: sample(mine))

        try vault.rotate()

        let new = try vault.key(minting: false)
        #expect(mac.key(Self.third) == new)
        let next = launched(mac)
        #expect(next.access(sample: .none) == .ready)
        #expect(try next.key(minting: false) == new)
    }

    @Test("a key item of another copy is replaced by one of Pesto's own")
    func whenTheItemInUseIsRefused_thenTheNewKeyIsStoredBesideIt() throws {
        let mac = FakeKeyItems([Self.first: .foreign(mine)])
        let vault = launched(mac)
        _ = try vault.access(sample: sample(mine))

        try vault.rotate()

        #expect(try mac.key(Self.second) == vault.key(minting: false))
    }

    @Test("a Keychain that stores nothing keeps the old key in use")
    func whenNothingCanBeStored_thenTheOldKeyStays() throws {
        let mac = FakeKeyItems([Self.first: .foreign(mine)])
        mac.addStatus = errSecIO
        let vault = launched(mac)
        _ = try vault.access(sample: sample(mine))

        #expect(throws: BlobEncryption.Error.keychainAccessFailed(errSecIO)) { try vault.rotate() }
        #expect(try vault.key(minting: false) == mine)
    }

    @Test("only Pesto's own spelling of a name counts, and the numbers cannot run over")
    func whenANameIsForged_thenItIsNotAKeyOfPestos() {
        let forged = ["007", "+5", "0", "1", "100", "\(Int.max)", "x", ""].map { "\(Self.first).\($0)" }

        #expect(HistoryKeyAccount.all(in: forged).isEmpty)
        #expect(HistoryKeyAccount.all(in: [Self.first, Self.third, "\(Self.first).10", "\(AppIdentity.bundleID).x"])
            == ["\(Self.first).10", Self.third, Self.first])
        #expect(HistoryKeyAccount.next(after: forged) == Self.first)
        #expect(HistoryKeyAccount.next(after: [Self.first, Self.second]) == Self.third)
        #expect(HistoryKeyAccount.next(after: ["\(Self.first).99"]) == "\(Self.first).98")
    }
}
