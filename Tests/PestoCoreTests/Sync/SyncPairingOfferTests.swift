// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation
import Testing
@testable import PestoCore

@Suite("Sync pairing by code: the offer, its payload, the key fingerprint and the tags (ADR 0121)")
struct SyncPairingOfferTests {
    let vaultID = Data((0..<16).map { UInt8($0) })
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let approver = SyncDeviceKeys.generate()
    let joiner = SyncDeviceKeys.generate()

    private func offer(_ role: SyncPairingRole = .approve, deviceID: String = "mac-a") -> SyncPairingOffer {
        SyncPairingOffer.make(
            role: role, vaultID: vaultID, deviceID: deviceID, keys: approver.publicKeys, now: now
        )
    }

    private func request(tag offer: SyncPairingOffer? = nil, from keys: SyncDeviceKeys? = nil) throws
    -> SyncJoinRequest {
        let keys = keys ?? joiner
        var request = SyncJoinRequest(
            deviceID: "iphone-b", name: "Studio iPhone", keys: keys.publicKeys, vaultID: vaultID,
            approverKeyID: approver.publicKeys.keyID, createdAt: now
        )
        if let offer {
            request.pairingTag = SyncPairingTag.forRequest(request, approver: approver.publicKeys, offer: offer)
        }
        return try request.signed(by: keys)
    }

    @Test("a payload carries every field and reads back the same")
    func whenPayloadRoundTrips_thenEveryFieldSurvives() throws {
        let made = offer(.join, deviceID: "mac-b-2")
        let read = try SyncPairingOffer.parse(made.payload)
        #expect(read == made)
        #expect(made.payload.hasPrefix(SyncPairingOffer.prefix))
        #expect(made.secret.count == 32 && made.fingerprint.count == 32)
        #expect(made.expiresAt == now.addingTimeInterval(SyncPairingOffer.lifetime))
        #expect(made.payload.utf8.count < 256, "small enough for a QR code a camera reads at arm's length")
    }

    @Test("a device id that could leave the sync folder is refused in a code, a request and a grant")
    func whenADeviceIDHoldsPathCharacters_thenParsingRefusesIt() throws {
        for bad in [
            "../a",
            "a/b",
            ".hidden",
            "a\\b",
            "a b",
            "-a",
            "_a",
            "café",
            String(repeating: "a", count: 65),
            ""
        ] {
            if bad.utf8.count <= SyncPairingOffer.maxDeviceIDBytes {
                #expect(throws: (any Error).self) { try SyncPairingOffer.parse(offer(deviceID: bad).payload) }
            }
            let request = try SyncJoinRequest(
                deviceID: bad, name: "x", keys: joiner.publicKeys, vaultID: vaultID,
                approverKeyID: approver.publicKeys.keyID, createdAt: now
            ).signed(by: joiner)
            #expect(throws: (any Error).self) { try SyncJoinRequest.parse(request.serialized()) }
            var grant = try SyncGrant.seal(
                key: SyncKey.generate(), vaultID: vaultID, epoch: 1, to: self.request(), approver: approver
            )
            grant.forDeviceID = bad
            #expect(throws: (any Error).self) { try SyncGrant.parse(grant.serialized()) }
        }
        #expect(SyncPairingOffer.make(
            role: .approve, vaultID: vaultID, deviceID: String(repeating: "a", count: 90),
            keys: approver.publicKeys, now: now
        ).deviceID.utf8.count == SyncPairingOffer.maxDeviceIDBytes)
        for good in ["mac-a", UUID().uuidString] {
            #expect(try SyncPairingOffer.parse(offer(deviceID: good).payload).deviceID == good)
        }
    }

    @Test("two offers never share a secret")
    func whenTwoOffersAreMade_thenTheirSecretsDiffer() {
        #expect(offer().secret != offer().secret)
    }

    @Test("the payload holds no key: not the sync key, not a private half")
    func whenPayloadIsDecoded_thenItHoldsNoKey() throws {
        let raw = try #require(SyncPairingOffer.rawBytes(of: offer().payload))
        #expect(raw.range(of: approver.signing.rawRepresentation) == nil)
        #expect(raw.range(of: approver.agreement.rawRepresentation) == nil)
        #expect(raw.range(of: approver.publicKeys.signing) == nil, "only a fingerprint of the public keys")
    }

    @Test("parsing is strict: a damaged, foreign, newer or oversized payload is refused")
    func whenPayloadIsDamaged_thenParseRefuses() throws {
        let good = offer().payload
        let raw = try #require(SyncPairingOffer.rawBytes(of: good))
        #expect(throws: SyncPairingOffer.ParseError.notPesto) { try SyncPairingOffer.parse("https://example.com") }
        #expect(throws: SyncPairingOffer.ParseError.newerVersion) {
            try SyncPairingOffer.parse("PESTO-PAIR:2:" + good.dropFirst(SyncPairingOffer.prefix.count))
        }
        for cut in [1, 10, 40, raw.count - 1] {
            #expect(throws: SyncPairingOffer.ParseError.malformed) {
                try SyncPairingOffer.parse(SyncPairingOffer.encode(raw.prefix(cut)))
            }
        }
        #expect(throws: SyncPairingOffer.ParseError.malformed) {
            try SyncPairingOffer.parse(SyncPairingOffer.encode(raw + Data([0])))
        }
        #expect(throws: SyncPairingOffer.ParseError.malformed) {
            try SyncPairingOffer.parse(good + String(repeating: "A", count: 400))
        }
        var badRole = raw
        badRole[1] = 9
        #expect(throws: SyncPairingOffer.ParseError.malformed) {
            try SyncPairingOffer.parse(SyncPairingOffer.encode(badRole))
        }
    }

    @Test("random bytes never crash the parser")
    func whenPayloadIsRandom_thenParseNeverCrashes() {
        for length in 0..<200 {
            let bytes = Data((0..<length).map { _ in UInt8.random(in: 0...255) })
            _ = try? SyncPairingOffer.parse(SyncPairingOffer.encode(bytes))
            _ = try? SyncPairingOffer.parse(SyncPairingOffer.prefix + (String(bytes: bytes, encoding: .utf8) ?? ""))
        }
    }

    @Test("the fingerprint covers both public keys, so swapping either one changes it")
    func whenEitherKeyChanges_thenTheFingerprintChanges() {
        let keys = approver.publicKeys
        let other = joiner.publicKeys
        let fingerprint = SyncPairingTag.fingerprint(of: keys)
        #expect(fingerprint.count == 32)
        #expect(fingerprint != SyncPairingTag.fingerprint(of: .init(signing: keys.signing, agreement: other.agreement)))
        #expect(fingerprint != SyncPairingTag.fingerprint(of: .init(signing: other.signing, agreement: keys.agreement)))
    }

    @Test("a request tag verifies only under the offer, the keys and the vault it was made for")
    func whenAnythingTheTagBindsChanges_thenTheTagFails() throws {
        let made = offer()
        let tagged = try request(tag: made)
        #expect(SyncPairingTag.verifies(tagged, approver: approver.publicKeys, offer: made))

        #expect(!SyncPairingTag.verifies(tagged, approver: approver.publicKeys, offer: offer()), "another offer")
        #expect(!SyncPairingTag.verifies(tagged, approver: joiner.publicKeys, offer: made), "another approver")
        var swapped = tagged
        swapped.keys = SyncDeviceKeys.generate().publicKeys
        #expect(!SyncPairingTag.verifies(swapped, approver: approver.publicKeys, offer: made), "a swapped joiner")
        var moved = tagged
        moved.deviceID = "iphone-c"
        #expect(!SyncPairingTag.verifies(moved, approver: approver.publicKeys, offer: made), "another device id")
        var otherGroup = tagged
        otherGroup.vaultID = Data(repeating: 9, count: 16).hexString
        #expect(!SyncPairingTag.verifies(otherGroup, approver: approver.publicKeys, offer: made), "another group")
        var undecodable = tagged
        undecodable.vaultID = "not hex"
        #expect(!SyncPairingTag.verifies(undecodable, approver: approver.publicKeys, offer: made), "a damaged id")
        var empty = tagged
        empty.pairingTag = ""
        #expect(!SyncPairingTag.verifies(empty, approver: approver.publicKeys, offer: made))
        #expect(try !SyncPairingTag.verifies(request(), approver: approver.publicKeys, offer: made), "untagged")
    }

    @Test("a grant tag covers the sealed key and the epoch, and verifies only for that grant")
    func whenTheGrantChanges_thenItsTagFails() throws {
        let made = offer(.join)
        let request = try request()
        let grant = try SyncGrant.seal(
            key: SyncKey.generate(), vaultID: vaultID, epoch: 3, to: request, approver: approver, pairing: made
        )
        #expect(SyncPairingTag.verifies(grant, joiner: request.keys, offer: made))
        var otherEpoch = grant
        otherEpoch.epoch = 4
        #expect(!SyncPairingTag.verifies(otherEpoch, joiner: request.keys, offer: made))
        var otherKey = grant
        otherKey.sealedKey = Data(repeating: 7, count: grant.sealedKey.count)
        #expect(!SyncPairingTag.verifies(otherKey, joiner: request.keys, offer: made))
        #expect(!SyncPairingTag.verifies(grant, joiner: request.keys, offer: offer(.join)))
        #expect(!SyncPairingTag.verifies(grant, joiner: SyncDeviceKeys.generate().publicKeys, offer: made))
        var otherEncapsulation = grant
        otherEncapsulation.encapsulatedKey = Data(repeating: 5, count: grant.encapsulatedKey.count)
        var otherDevice = grant
        otherDevice.forDeviceID = "iphone-c"
        var otherApprover = grant
        otherApprover.approver = SyncDeviceKeys.generate().publicKeys
        var otherGroup = grant
        otherGroup.vaultID = Data(repeating: 9, count: 16).hexString
        for (label, changed) in [
            ("encapsulated key", otherEncapsulation), ("device", otherDevice), ("approver", otherApprover),
            ("group", otherGroup)
        ] {
            #expect(!SyncPairingTag.verifies(changed, joiner: request.keys, offer: made), "\(label)")
        }
    }

    @Test("an untagged request and grant serialize to exactly the bytes they always had")
    func whenNoTagIsSet_thenTheBytesAreUnchanged() throws {
        let request = try request()
        let json = try #require(String(data: request.serialized(), encoding: .utf8))
        #expect(!json.contains("pairingTag"))
        let grant = try SyncGrant.seal(
            key: SyncKey.generate(),
            vaultID: vaultID,
            epoch: 1,
            to: request,
            approver: approver
        )
        let grantJSON = try #require(String(data: grant.serialized(), encoding: .utf8))
        #expect(!grantJSON.contains("pairingTag"))
        #expect(try SyncJoinRequest.parse(request.serialized()) == request)
    }

    @Test("a tagged request still verifies its signature, and an empty tag is malformed")
    func whenTheTagIsSigned_thenStrippingItBreaksTheSignature() throws {
        let tagged = try request(tag: offer())
        #expect(try SyncJoinRequest.parse(tagged.serialized()) == tagged)
        var stripped = tagged
        stripped.pairingTag = nil
        #expect(throws: SyncError.badSignature) { try SyncJoinRequest.parse(stripped.serialized()) }
        var empty = tagged
        empty.pairingTag = ""
        #expect(throws: (any Error).self) { try SyncJoinRequest.parse(empty.serialized()) }
    }

    @Test("a device name is shown cleaned: no control or bidi characters, no line breaks, capped")
    func whenANameCarriesInvisibleCharacters_thenTheShownNameDropsThem() {
        #expect(SyncDeviceName.shown("Mac\u{202E}koob") == "Mackoob")
        #expect(SyncDeviceName.shown("Mac\u{200B}Book\nAir") == "MacBook Air")
        #expect(SyncDeviceName.shown("  ") == SyncDeviceName.unnamed)
        #expect(SyncDeviceName.shown(String(repeating: "a", count: 300)).count == SyncDeviceName.maxLength)
        #expect(SyncDeviceName.shown("Cafe\u{301}") == "Caf\u{E9}")
    }

    @Test("a quoted name is isolated, so a right-to-left name cannot reorder the sentence around it")
    func whenANameIsQuoted_thenItIsIsolated() {
        #expect(SyncDeviceName.quoted("Studio\u{202E}Mac") == "\u{201C}\u{2068}StudioMac\u{2069}\u{201D}")
    }
}
