// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation
import SwiftData
import Testing
@testable import PestoCore

@Suite("A clip's secret verdict travels with it (ADR 0003)", .serialized)
@MainActor
struct SyncSecretCategoryTests {
    private func itemMeta(_ record: SyncRecord) throws -> SyncItemRecord {
        try record.decodeMetadata(SyncItemRecord.self)
    }

    private func itemRecords(_ records: [SyncRecord]) -> [SyncRecord] {
        records.filter { $0.kind == .item }
    }

    /// An item record as another device would write it, with the category it carries (nil: none).
    private func crafted(
        _ text: String, category: String?, wall: UInt64 = 1_800_000_100_000, id: UUID = UUID(), title: String? = nil
    ) throws
    -> SyncRecord {
        let payload = Data(text.utf8)
        var meta = SyncItemRecord(
            id: id, plainHash: Data(SHA256.hash(data: payload)).hexString,
            mimeType: "public.utf8-plain-text", timestamp: Date(timeIntervalSince1970: TimeInterval(wall / 1000))
        )
        meta.curation.sensitivity = category
        meta.curation.customTitle = title
        return try SyncRecord(
            kind: .item, sequence: 1, stamp: SyncStamp(wallMillis: wall, counter: 0, deviceID: "mac-x"),
            metadata: SyncRecord.encode(meta), payload: payload
        )
    }

    private func treatAsSecret(_ text: String, on mac: SyncWorld.Mac, world: SyncWorld) async throws {
        world.tick()
        let clip = try #require(try world.clip(text, on: mac))
        #expect(try await mac.service.treatAsSecret(id: clip.id) == .saved)
    }

    @Test("a clip the person hid is written with its category when secrets sync")
    func whenClipIsMarkedSecretAndSecretsSync_thenRecordCarriesMarkedSecret() async throws {
        let world = try SyncWorld()
        let a = world.macs[0]
        try await world.copy("lunch with the board", on: a)
        try await treatAsSecret("lunch with the board", on: a, world: world)

        let records = try await world.publish(from: a, includeSensitive: true)

        let sent = try #require(itemRecords(records).first)
        #expect(try itemMeta(sent).curation.sensitivity == "marked_secret")
    }

    @Test("a clip that is not secret carries no category")
    func whenClipIsPlain_thenRecordCarriesNone() async throws {
        let world = try SyncWorld()
        try await world.copy("hello", on: world.macs[0])

        let records = try await world.publish(from: world.macs[0], includeSensitive: true)

        #expect(try itemMeta(#require(itemRecords(records).first)).curation.sensitivity == nil)
    }

    @Test("a hidden clip arrives hidden on the other device, with only a mask stored")
    func whenRecordCarriesMarkedSecret_thenInsertedClipIsMasked() async throws {
        let world = try SyncWorld()
        let (a, b) = (world.macs[0], world.macs[1])
        try await world.copy("lunch with the board", on: a)
        try await treatAsSecret("lunch with the board", on: a, world: world)
        try await world.apply(world.publish(from: a, includeSensitive: true), on: b)

        let arrived = try #require(try world.clip("lunch with the board", on: b))
        #expect(arrived.sensitivity == .markedSecret)
        #expect(arrived.sensitivityMaskedPreview == "••••")
        #expect(arrived.previewText.isEmpty && arrived.legacySensitivityMaskedPreview == nil)
        #expect(arrived.previewCiphertext != nil)
        #expect(!arrived.displayPreviewText.contains("board"))
        #expect(!arrived.analysisPending)
    }

    @Test("a category the sender found stays when this device's scan finds nothing")
    func whenRecordCarriesCreditCardAndLocalScanFindsNothing_thenReceiverKeepsCarriedCategory() async throws {
        let world = try SyncWorld()
        let b = world.macs[1]
        let text = "lunch with the board"
        #expect(SensitiveContentDetector.detect(in: text) == nil)

        try await world.apply([crafted(text, category: "credit_card")], on: b)

        let arrived = try #require(try world.clip(text, on: b))
        #expect(arrived.sensitivity == .creditCard)
        #expect(arrived.sensitivityMaskedPreview?.contains("board") == false)
    }

    @Test("a record with no category is still judged by this device's own scan")
    func whenRecordCarriesNoCategoryAndLocalScanFindsSecret_thenReceiverMasks() async throws {
        let world = try SyncWorld()
        let b = world.macs[1]
        let card = "4111 1111 1111 1111"

        try await world.apply([crafted(card, category: nil)], on: b)

        #expect(try world.clip(card, on: b)?.sensitivity == .creditCard)
    }

    @Test("a later record that adds the category hides a clip that was plain, and drops its recognized text")
    func whenUpdateRecordAddsMarkedSecret_thenExistingClipIsMaskedAndLosesRecognizedText() async throws {
        let world = try SyncWorld()
        let (a, b) = (world.macs[0], world.macs[1])
        try await world.copy("lunch with the board", on: a)
        try await world.apply(world.publish(from: a, includeSensitive: true), on: b)
        let before = try #require(try world.clip("lunch with the board", on: b))
        #expect(before.sensitivity == nil)
        try b.recognizedTexts.save(String(repeating: "board ", count: 120), for: before.id)

        try await treatAsSecret("lunch with the board", on: a, world: world)
        try await world.apply(world.publish(from: a, includeSensitive: true), on: b)

        let after = try #require(try world.clip("lunch with the board", on: b))
        #expect(after.sensitivity == .markedSecret)
        #expect(after.embeddingData == nil)
        #expect(!b.recognizedTexts.exists(for: after.id))
    }

    @Test("a later record that lacks the category never shows a clip that is hidden here")
    func whenUpdateRecordDropsCategory_thenReceiverStaysMasked() async throws {
        let world = try SyncWorld()
        let b = world.macs[1]
        let id = UUID()
        let text = "lunch with the board"
        try await world.apply([crafted(text, category: "marked_secret", id: id)], on: b)

        try await world.apply([crafted(text, category: nil, wall: 1_800_000_200_000, id: id, title: "newer")], on: b)

        let clip = try #require(try world.clip(text, on: b))
        #expect(clip.customTitle == "newer", "the rest of the update still applies")
        #expect(clip.sensitivity == .markedSecret)
        #expect(clip.sensitivityMaskedPreview == "••••")
    }

    @Test("this device's Not a Secret wins over a later record from another device that still says hidden")
    func whenThePersonShowedTheClipHere_thenASyncedHideDoesNotHideItAgain() async throws {
        let world = try SyncWorld()
        let b = world.macs[1]
        let id = UUID()
        let text = "lunch with the board"
        try await world.apply([crafted(text, category: "marked_secret", id: id)], on: b)
        let hidden = try #require(try world.clip(text, on: b))
        #expect(try await b.service.showAsNotSecret(id: hidden.id) == .saved)
        #expect(try world.clip(text, on: b)?.sensitivity == nil)

        try await world.apply(
            [crafted(text, category: "marked_secret", wall: 1_800_000_200_000, id: id, title: "newer")], on: b
        )

        let clip = try #require(try world.clip(text, on: b))
        #expect(clip.customTitle == "newer", "the rest of the update still applies")
        #expect(clip.sensitivity == nil)
    }

    @Test("a Not a Secret never relaxes a category found by its exact shape, such as a card number")
    func whenTheCarriedCategoryIsAHardMatch_thenItIsAdoptedDespiteNotASecret() async throws {
        let world = try SyncWorld()
        let b = world.macs[1]
        let id = UUID()
        let text = "lunch with the board"
        try await world.apply([crafted(text, category: "marked_secret", id: id)], on: b)
        let hidden = try #require(try world.clip(text, on: b))
        #expect(try await b.service.showAsNotSecret(id: hidden.id) == .saved)

        try await world.apply([crafted(text, category: "credit_card", wall: 1_800_000_200_000, id: id)], on: b)

        #expect(try world.clip(text, on: b)?.sensitivity == .creditCard)
    }

    @Test("a category this version does not know is read as a hidden secret")
    func whenRecordCarriesUnknownCategory_thenTreatedAsMarkedSecret() async throws {
        let world = try SyncWorld()
        let b = world.macs[1]

        try await world.apply([crafted("lunch with the board", category: "from_the_future")], on: b)

        #expect(try world.clip("lunch with the board", on: b)?.sensitivity == .markedSecret)
    }

    @Test("a record written before the field existed decodes, and the field is ignored by a reader without it")
    func whenRecordPredatesSensitivityField_thenDecodes() throws {
        let old = Data(#"{"tags":[],"isPinned":false}"#.utf8)
        #expect(try JSONDecoder().decode(SyncCuration.self, from: old).sensitivity == nil)

        struct OldShape: Codable { var tags: [String]
            var isPinned: Bool
        }
        var curation = SyncCuration()
        curation.sensitivity = "marked_secret"
        let written = try JSONEncoder().encode(curation)
        #expect(try JSONDecoder().decode(OldShape.self, from: written).isPinned == false)
    }

    @Test("a secret that arrives teaches no rule")
    func whenRemoteSecretArrives_thenNoLearnedRuleIsAdded() async throws {
        let world = try SyncWorld()
        let b = world.macs[1]

        try await world.apply([crafted("lunch with the board", category: "marked_secret")], on: b)

        let rules = b.service.learnedRules.all()
        #expect(rules.isEmpty)
    }

    @Test("a credential never carries a category, and never leaves")
    func whenClipIsCredential_thenRecordCarriesNoCategory() async throws {
        let world = try SyncWorld()
        let a = world.macs[0]
        try await world.copy("hunter2-from-a-manager", on: a)
        let context = ModelContext(a.container)
        let item = try #require(try context.fetch(FetchDescriptor<ClipboardItem>()).first)
        item.sensitivityRaw = SensitivityCategory.credential.rawValue
        try context.saveOrRollback()

        #expect(item.syncSensitivity == nil)
        let records = try await world.publish(from: a, includeSensitive: true)
        #expect(itemRecords(records).isEmpty)
    }

    @Test("a change of category is a change the fingerprint sees")
    func whenCategoryChanges_thenFingerprintChanges() throws {
        let context = try ModelContext(ModelContainerSetup.makeInMemory())
        let item = ClipboardItem(
            type: .text, previewText: "", contentHash: "h", byteSize: 1, deviceID: "d", sequenceNumber: 1
        )
        context.insert(item)
        let plain = item.syncFingerprintValue()

        item.sensitivityRaw = SensitivityCategory.markedSecret.rawValue

        #expect(item.syncFingerprintValue() != plain)
    }

    @Test("pinning a received secret on a device that does not sync secrets leaves the origin untouched")
    func whenReceiverPinsSecretWithoutSyncingSecrets_thenOriginKeepsItsClip() async throws {
        let world = try SyncWorld(["mac-a", "mac-b"])
        let (a, b) = (world.macs[0], world.macs[1])
        try await world.copy("4111 1111 1111 1111", on: a)
        try await world.apply(world.publish(from: a, includeSensitive: true), on: b)
        #expect(try world.clips(on: b).count == 1)

        try await world.pin("4111 1111 1111 1111", on: b)
        let back = try await world.publish(from: b, includeSensitive: false)
        #expect(!back.contains { $0.kind == .tombstone })
        try await world.apply(back, on: a)

        #expect(try world.clips(on: a).count == 1)
    }

    @Test("turning secrets off on a receiver leaves the originating device's secret intact")
    func whenReceiverTurnsSecretsOff_thenOriginKeepsItsClip() async throws {
        let world = try SyncWorld(["mac-a", "mac-b"])
        let (a, b) = (world.macs[0], world.macs[1])
        try await world.copy("4111 1111 1111 1111", on: a)
        try await world.apply(world.publish(from: a, includeSensitive: true), on: b)
        world.tick()
        _ = try await b.service.restampForSync(.sensitive)

        try await world.apply(world.publish(from: b, includeSensitive: false), on: a)

        #expect(try world.clips(on: a).count == 1)
    }

    @Test("originating device can still withdraw its own clip after another device edited it")
    func whenOriginMarksClipSecretAfterRemotePin_thenOriginStillWithdraws() async throws {
        let world = try SyncWorld(["mac-a", "mac-b"])
        let (a, b) = (world.macs[0], world.macs[1])
        try await world.copy("shared note to hide later", on: a)
        try await world.apply(world.publish(from: a), on: b)
        try await world.pin("shared note to hide later", on: b)
        try await world.apply(world.publish(from: b), on: a)

        try await treatAsSecret("shared note to hide later", on: a, world: world)
        let withdrawal = try await world.publish(from: a, includeSensitive: false)
        try await world.apply(withdrawal, on: b)

        #expect(try world.clips(on: b).isEmpty)
    }

    @Test("marking a clip secret while its outbox record is in flight still withdraws it afterwards")
    func whenMarkedSecretDuringOutboxWrite_thenNextPassWithdraws() async throws {
        let world = try SyncWorld(["mac-a", "mac-b"])
        let (a, b) = (world.macs[0], world.macs[1])
        try await world.copy("my plain looking passphrase", on: a)
        world.tick()
        let outbox = try await a.service.buildOutbox(includeSensitive: false, syncKey: world.key)
        #expect(outbox.records.count == 1)
        world.tick()
        let secretID = try #require(try world.clips(on: a).first).id
        _ = try await a.service.treatAsSecret(id: secretID)
        try await a.service.commitOutbox(outbox)
        try await world.apply(outbox.records, on: b)

        try await world.apply(world.publish(from: a), on: b)

        #expect(try world.clips(on: b).isEmpty)
    }

    @Test("a failed withdrawal write retries and a committed withdrawal survives snapshot compaction")
    func whenWithdrawalFailsOrCompacts_thenWithdrawalStillReachesPeers() async throws {
        let world = try SyncWorld(["mac-a", "mac-b"])
        let (a, b) = (world.macs[0], world.macs[1])
        try await world.copy("withdraw across compaction", on: a)
        try await world.apply(world.publish(from: a), on: b)
        #expect(try world.clips(on: b).count == 1)

        try await treatAsSecret("withdraw across compaction", on: a, world: world)
        // Simulate failed write: build outbox without committing; next build must still emit the withdrawal.
        let failedOutbox = try await a.service.buildOutbox(includeSensitive: false, syncKey: world.key)
        #expect(failedOutbox.records.contains { $0.kind == .tombstone })
        let retryOutbox = try await a.service.buildOutbox(includeSensitive: false, syncKey: world.key)
        #expect(retryOutbox.records.contains { $0.kind == .tombstone })
        try await a.service.commitOutbox(retryOutbox)

        // Simulate compaction before B synced the withdrawal: markOwnForSnapshot must re-emit it.
        _ = try await a.service.markOwnForSnapshot(deviceID: "mac-a")
        let snapshotOutbox = try await a.service.buildOutbox(includeSensitive: false, syncKey: world.key)
        let tombstones = snapshotOutbox.records.filter { $0.kind == .tombstone }
        #expect(tombstones.count == 1)
        try await world.apply(snapshotOutbox.records, on: b)

        #expect(try world.clips(on: b).isEmpty)
    }
}
