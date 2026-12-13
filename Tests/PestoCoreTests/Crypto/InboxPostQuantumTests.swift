// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation
import Testing
@testable import PestoCore

@Suite("Post-quantum iOS inbox (X-Wing HPKE v2 with v1 fallback)")
struct InboxPostQuantumTests {
    private let date = Date(timeIntervalSince1970: 1_800_000_000.123)

    private func makePQPair() throws -> InboxPrivateKeyPair {
        try #require(PostQuantumSupport.isAvailable ? InboxKeyStore(secrets: MemorySecrets()).loadOrCreatePair() : nil)
    }

    @Test("v2 public key serializes and parses with both X25519 and X-Wing keys, while v1 remains readable")
    func whenPublicKeyV1AndV2Serialized_thenBothParseAndDetectTampering() throws {
        let classical = Curve25519.KeyAgreement.PrivateKey()
        let v1Pub = InboxPublicKey(classical.publicKey)
        let v1Data = v1Pub.serialized()
        #expect(v1Data.count == 8 + 1 + 32)
        #expect(try InboxPublicKey.parse(v1Data) == v1Pub)

        let pair = try makePQPair()
        let v2Pub = InboxPublicKey(pair)
        let v2Data = v2Pub.serialized()
        #expect(v2Data.count == 8 + 1 + 32 + PostQuantumSupport.xWingPublicKeyBytes)
        #expect(v2Pub.version == 2)
        #expect(v2Pub.keyID != v1Pub.keyID)
        let parsedV2 = try InboxPublicKey.parse(v2Data)
        #expect(parsedV2 == v2Pub)
        #expect(parsedV2.pqRawRepresentation == pair.postQuantum?.publicKeyBytes)

        var truncated = v2Data.dropLast(1)
        #expect(throws: InboxError.damaged) {
            _ = try InboxPublicKey.parse(Data(truncated))
        }
        var badVersion = v2Data
        badVersion[8] = 3
        #expect(throws: InboxError.damaged) {
            _ = try InboxPublicKey.parse(badVersion)
        }
        truncated = Data(v2Data.dropLast(PostQuantumSupport.xWingPublicKeyBytes))
        #expect(throws: InboxError.damaged) {
            _ = try InboxPublicKey.parse(Data(truncated))
        }
    }

    @Test("v2 inbox envelope seals with X-Wing HPKE and opens with the companion private key")
    func whenSealedAsV2_thenOpensWithPairAndHidesPlaintext() throws {
        let pair = try makePQPair()
        let pub = InboxPublicKey(pair)
        let secretText = "quantum-safe shared clip \(UUID().uuidString)"
        let item = try #require(InboxItem.text(secretText, at: date))

        let sealed = try InboxEnvelope.seal(item, to: pub)
        #expect(sealed.prefix(8) == Data("PESTOINB".utf8))
        #expect(sealed[8] == 2)
        #expect(sealed.range(of: Data(secretText.utf8)) == nil)

        let opened = try InboxEnvelope.open(sealed, with: pair, refuseClassicalDowngrade: true)
        #expect(opened.payload == item.payload)
        #expect(opened.typeIdentifier == item.typeIdentifier)
    }

    @Test("v1-only reader refuses a v2 envelope with unsupportedVersion")
    func whenV1OnlyReaderOpensV2_thenThrowsUnsupportedVersion() throws {
        let pair = try makePQPair()
        let item = try #require(InboxItem.text("v2-only payload", at: date))
        let sealed = try InboxEnvelope.seal(item, to: InboxPublicKey(pair))

        #expect(throws: InboxError.unsupportedVersion) {
            _ = try InboxEnvelope.open(sealed, with: pair.classical)
        }
    }

    @Test("v1 classical envelope is refused when refuseClassicalDowngrade is true and pair has X-Wing")
    func whenV1DowngradeAttempted_thenRefusedWhenEnforced() throws {
        let pair = try makePQPair()
        let item = try #require(InboxItem.text("downgrade attempt", at: date))
        let v1Pub = InboxPublicKey(pair.classical.publicKey)
        let sealedV1 = try InboxEnvelope.seal(item, to: v1Pub, allowPostQuantum: false)
        #expect(sealedV1[8] == 1)

        // Default allows pre-upgrade v1 envelopes still waiting in the inbox.
        let openedLegacy = try InboxEnvelope.open(sealedV1, with: pair)
        #expect(openedLegacy.payload == item.payload)

        // Strict mode refuses v1 downgrade when X-Wing is present.
        #expect(throws: InboxError.downgradeRefused) {
            _ = try InboxEnvelope.open(sealedV1, with: pair, refuseClassicalDowngrade: true)
        }
    }

    @Test("tampered v2 header, keyID, encapsulated key, or ciphertext fails to open")
    func whenV2EnvelopeTampered_thenFails() throws {
        let pair = try makePQPair()
        let item = try #require(InboxItem.text("integrity test", at: date))
        let sealed = try InboxEnvelope.seal(item, to: InboxPublicKey(pair))

        for offset in [8, 12, 40, sealed.count - 1] {
            var mutated = sealed
            mutated[offset] ^= 0xFF
            #expect(throws: (any Error).self) {
                _ = try InboxEnvelope.open(mutated, with: pair)
            }
        }
    }

    @Test("SharedInbox publishes v2 key (>256 B), deposits v2 envelope, and InboxKeyStore persists companion key")
    func whenSharedInboxPublishesV2_thenDepositsAndPersistsPQKey() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("pesto-pq-inbox-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)

        let secrets = MemorySecrets()
        let store = InboxKeyStore(secrets: secrets)
        let pair1 = try store.loadOrCreatePair()
        let pair2 = try store.loadOrCreatePair()
        #expect(pair1.classical.rawRepresentation == pair2.classical.rawRepresentation)
        #expect(pair1.postQuantum == pair2.postQuantum)

        let inbox = SharedInbox(root: root)
        try inbox.publish(InboxPublicKey(pair1))
        let readBack = try #require(try inbox.publishedKey())
        #expect(readBack == InboxPublicKey(pair1))

        let item = try #require(InboxItem.text("end-to-end pq share", at: date))
        let fileURL = try inbox.deposit(item)
        let data = try inbox.contents(of: fileURL)
        #expect(data[8] == 2)
        let opened = try InboxEnvelope.open(data, with: pair2, refuseClassicalDowngrade: true)
        #expect(opened.payload == item.payload)
    }

    @Test("v1 fallback on a v2 public key writes classical keyID and opens with pair")
    func whenV2PublicKeySealedWithAllowPostQuantumFalse_thenOpensAsV1() throws {
        let pair = try makePQPair()
        let v2Pub = InboxPublicKey(pair)
        let item = try #require(InboxItem.text("v1 fallback to v2 key", at: date))
        let sealed = try InboxEnvelope.seal(item, to: v2Pub, allowPostQuantum: false)
        #expect(sealed[8] == 1)
        let opened = try InboxEnvelope.open(sealed, with: pair)
        #expect(opened.payload == item.payload)
    }

    @Test("v2 envelope fails with wrongKey for another pair and maxPictureBytes fits within maxFileBytes")
    func whenWrongPairOrMaxPictureSize_thenHandledCorrectly() throws {
        let pair1 = try makePQPair()
        let pair2 = try makePQPair()
        let item = try #require(InboxItem.text("wrong pair check", at: date))
        let sealed = try InboxEnvelope.seal(item, to: InboxPublicKey(pair1))
        #expect(throws: InboxError.wrongKey) {
            _ = try InboxEnvelope.open(sealed, with: pair2)
        }

        let maxPic = InboxItem(
            typeIdentifier: "public.png",
            payload: Data(repeating: 0x5A, count: InboxPolicy.maxPictureBytes),
            createdAt: date
        )
        let sealedMax = try InboxEnvelope.seal(maxPic, to: InboxPublicKey(pair1))
        #expect(sealedMax.count <= InboxPolicy.maxFileBytes)
    }
}
