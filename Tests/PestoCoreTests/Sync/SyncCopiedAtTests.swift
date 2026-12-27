// SPDX-License-Identifier: MIT
import Foundation
import SwiftData
import Testing
@testable import PestoCore

@Suite("Sync carries when a clip was first copied", .serialized)
@MainActor
struct SyncCopiedAtTests {
    private func use(_ text: String, on mac: SyncWorld.Mac, world: SyncWorld) throws -> Date {
        world.tick()
        let context = ModelContext(mac.container)
        let item = try #require(try context.fetch(FetchDescriptor<ClipboardItem>())
            .first { $0.blob?.decryptedText() == text })
        item.bringToFront(at: world.time.now)
        try context.saveOrRollback()
        return world.time.now
    }

    @Test("a clip pasted on one Mac arrives on another dated by its last use but placed by its first copy")
    func whenPastedBeforeSync_thenFirstCopyTravels() async throws {
        let world = try SyncWorld()
        let (a, b) = (world.macs[0], world.macs[1])
        try await world.copy("hello", on: a)
        let firstCopy = try #require(try world.clip("hello", on: a)).timestamp
        let lastUse = try use("hello", on: a, world: world)

        try await world.apply(world.publish(from: a), on: b)

        let arrived = try #require(try world.clip("hello", on: b))
        #expect(arrived.timestamp == lastUse)
        #expect(arrived.copiedAt == firstCopy)
        let echo = try await b.service.buildOutbox(includeSensitive: false, syncKey: world.key)
        #expect(echo.records.isEmpty, "taking the first copy time from a record writes nothing back")
    }

    @Test("a clip never used travels without a first-copy time, and nothing is sealed for it on the other Mac")
    func whenNeverUsed_thenNothingSealed() async throws {
        let world = try SyncWorld()
        let (a, b) = (world.macs[0], world.macs[1])
        try await world.copy("plain", on: a)

        try await world.apply(world.publish(from: a), on: b)

        let arrived = try #require(try world.clip("plain", on: b))
        #expect(arrived.metadata.copiedAt == nil)
        #expect(arrived.copiedAt == arrived.timestamp)
    }

    @Test("a paste after the clip has synced writes no record: it is this Mac's own business")
    func whenPastedAfterSync_thenNothingToPublish() async throws {
        let world = try SyncWorld()
        let a = world.macs[0]
        try await world.copy("hello", on: a)
        try await world.publish(from: a)
        _ = try use("hello", on: a, world: world)

        let records = try await world.publish(from: a)

        #expect(records.isEmpty)
    }

    @Test("saving an already synced selection moves it locally while the peer keeps its own order")
    func whenSavedSelectionMatchesAClipOnBothDevices_thenOnlyTheSavingDeviceReorders() async throws {
        let world = try SyncWorld(["phone", "mac"])
        let (phone, mac) = (world.macs[0], world.macs[1])
        let time = world.time
        await phone.service.updateClock { time.now }
        try await world.copy("older", on: phone)
        try await world.copy("newer", on: phone)
        try await world.apply(world.publish(from: phone), on: mac)
        let id = try #require(try world.clip("older", on: phone)).id

        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("pesto-selection-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        let inbox = SharedInbox(root: directory)
        let key = try InboxKeyStore(secrets: MemorySecrets()).loadOrCreate()
        try inbox.publish(InboxPublicKey(key.publicKey))
        world.tick()
        try inbox.deposit(#require(InboxItem.text("older", at: world.time.now)))
        let report = await InboxDrain(inbox: inbox, privateKey: key, clock: { time.now }).run(into: phone.service)

        #expect(report.added == 1)
        #expect(try world.clips(on: phone).max(by: { $0.timestamp < $1.timestamp })?.id == id)
        #expect(try await world.publish(from: phone).isEmpty)
        #expect(try world.clips(on: mac).max(by: { $0.timestamp < $1.timestamp })?.blob?.decryptedText() == "newer")
    }

    @Test(
        "two Macs that copied the same text agree on the earlier first copy once the earlier Mac writes a record"
    )
    func whenBothCopied_thenEarlierFirstCopyWins() async throws {
        let world = try SyncWorld()
        let (a, b) = (world.macs[0], world.macs[1])
        try await world.copy("shared", on: a)
        let earlier = try #require(try world.clip("shared", on: a)).timestamp
        try await world.copy("shared", on: b)
        try world.setTitle("T", of: "shared", on: b)

        try await world.apply(world.publish(from: b), on: a)
        try world.setTitle("From A", of: "shared", on: a)
        try await world.apply(world.publish(from: a), on: b)

        #expect(try world.clip("shared", on: a)?.copiedAt == earlier)
        #expect(try world.clip("shared", on: b)?.copiedAt == earlier)
    }

    @Test("a record written before the field existed still applies")
    func whenOldRecord_thenDecodes() throws {
        let old = Data(#"{"tags":[],"isPinned":false}"#.utf8)
        let curation = try JSONDecoder().decode(SyncCuration.self, from: old)
        #expect(curation.copiedAt == nil)
    }

    private func newestText(on mac: SyncWorld.Mac, world: SyncWorld) throws -> String? {
        try world.clips(on: mac).max { $0.timestamp < $1.timestamp }?.blob?.decryptedText()
    }

    private func clockedWorld() async throws -> SyncWorld {
        let world = try SyncWorld()
        let box = world.time
        for mac in world.macs {
            await mac.service.updateClock { box.now }
        }
        return world
    }

    @Test("a clip copied again moves to the front on the other device and writes nothing back")
    func whenCopiedAgain_thenItMovesOnThePeer() async throws {
        let world = try await clockedWorld()
        let (a, b) = (world.macs[0], world.macs[1])
        try await world.copy("older", on: a)
        try await world.copy("newer", on: a)
        try await world.apply(world.publish(from: a), on: b)

        try await world.copy("older", on: a)
        try await world.apply(world.publish(from: a), on: b)

        #expect(try newestText(on: b, world: world) == "older")
        #expect(try await world.publish(from: b).isEmpty)
    }

    @Test("a re-copy whose record loses to a later edit still moves the clip, and the edit stays")
    func whenTheRecordLoses_thenTheMoveCountsAndTheEditStays() async throws {
        let world = try await clockedWorld()
        let (a, b) = (world.macs[0], world.macs[1])
        try await world.copy("older", on: a)
        try await world.copy("newer", on: a)
        try await world.apply(world.publish(from: a), on: b)
        try await world.copy("older", on: a)
        try world.setTitle("Named here", of: "older", on: b)

        try await world.apply(world.publish(from: a), on: b)

        #expect(try newestText(on: b, world: world) == "older")
        #expect(try world.clip("older", on: b)?.customTitle == "Named here")
        try await world.publish(from: b)
        #expect(try await world.publish(from: b).isEmpty)
    }

    @Test("a re-copy made before a peer's edit was read never undoes that edit, on either device")
    func whenCopiedAgainWithoutTheEdit_thenTheEditWinsOnBoth() async throws {
        let world = try await clockedWorld()
        let (a, b) = (world.macs[0], world.macs[1])
        try await world.copy("note", on: a)
        try await world.copy("newer", on: a)
        try await world.apply(world.publish(from: a), on: b)
        let id = try #require(try world.clip("note", on: a)).id
        world.tick()
        _ = try await a.service.togglePinned(id: id)
        try world.setTitle("Kept", of: "note", on: a)
        let edit = try await world.publish(from: a)

        try await world.copy("note", on: b)
        try await world.apply(world.publish(from: b), on: a)
        try await world.apply(edit, on: b)
        try await world.apply(world.publish(from: a), on: b)
        try await world.apply(world.publish(from: b), on: a)

        for mac in [a, b] {
            let clip = try #require(try world.clip("note", on: mac))
            #expect(clip.isPinned)
            #expect(clip.customTitle == "Kept")
            #expect(try newestText(on: mac, world: world) == "note")
        }
        #expect(try await world.publish(from: a).isEmpty)
        #expect(try await world.publish(from: b).isEmpty)
    }

    @Test("a re-copy of a text the peer has edited since brings the clip forward and never the old text back")
    func whenCopiedAgainWithTheOldText_thenTheEditedTextStays() async throws {
        let world = try await clockedWorld()
        let (a, b) = (world.macs[0], world.macs[1])
        try await world.copy("first words", on: a)
        try await world.apply(world.publish(from: a), on: b)
        world.tick()
        let id = try #require(try world.clip("first words", on: a)).id
        _ = try await a.service.updateText(id: id, text: "better words")

        try await world.copy("first words", on: b)
        try await world.apply(world.publish(from: b), on: a)

        #expect(try world.clip("better words", on: a) != nil)
        #expect(try world.clip("first words", on: a) == nil)
        try await world.apply(world.publish(from: a), on: b)
        #expect(try world.clip("better words", on: b) != nil)
        #expect(try world.clip("first words", on: b) == nil)
    }

    @Test("an edit made after a re-copy counts as the later edit")
    func whenEditedAfterCopyingAgain_thenThatEditWins() async throws {
        let world = try await clockedWorld()
        let (a, b) = (world.macs[0], world.macs[1])
        try await world.copy("note", on: a)
        try await world.apply(world.publish(from: a), on: b)
        try world.setTitle("From A", of: "note", on: a)
        let earlier = try await world.publish(from: a)
        try await world.copy("note", on: b)
        try world.setTitle("From B", of: "note", on: b)

        try await world.apply(world.publish(from: b), on: a)
        try await world.apply(earlier, on: b)

        #expect(try world.clip("note", on: a)?.customTitle == "From B")
        #expect(try world.clip("note", on: b)?.customTitle == "From B")
    }

    @Test("a clip copied again after the other device deleted it comes back there")
    func whenCopiedAgainAfterAPeersDelete_thenItReturns() async throws {
        let world = try await clockedWorld()
        let (a, b) = (world.macs[0], world.macs[1])
        try await world.copy("note", on: a)
        try await world.apply(world.publish(from: a), on: b)
        world.tick()
        let id = try #require(try world.clip("note", on: b)).id
        try await b.service.deleteItem(id: id)
        let deletion = try await world.publish(from: b)

        try await world.copy("note", on: a)
        try await world.apply(deletion, on: a)
        #expect(try world.clip("note", on: a) != nil)

        try await world.apply(world.publish(from: a), on: b)
        #expect(try world.clip("note", on: b) != nil)
    }

    @Test("a clip that outlived a deletion ends the same everywhere, though one device refused an edit from before it")
    func whenAnEditIsOlderThanTheDeletion_thenTheDevicesStillAgree() async throws {
        let world = try await clockedWorld()
        let (a, b, c) = (world.macs[0], world.macs[1], world.macs[2])
        try await world.copy("note", on: a)
        let first = try await world.publish(from: a)
        try await world.apply(first, on: b)
        try await world.apply(first, on: c)
        try world.setTitle("From C", of: "note", on: c)
        let edit = try await world.publish(from: c)
        world.tick()
        let id = try #require(try world.clip("note", on: b)).id
        try await b.service.deleteItem(id: id)
        let deletion = try await world.publish(from: b)
        try await world.apply(edit, on: b)

        try await world.copy("note", on: a)
        try await world.apply(world.publish(from: a), on: b)
        try await world.apply(edit, on: a)
        try await world.apply(deletion, on: a)
        try await world.apply(world.publish(from: a), on: b)

        #expect(try world.clip("note", on: a)?.customTitle == "From C")
        #expect(try world.clip("note", on: b)?.customTitle == "From C")
    }

    @Test("a device that copied a clip again sends it once more when it takes an older edit of another device")
    func whenAnOlderEditArrivesAfterARecopy_thenTheRecopyingDeviceStatesItAgain() async throws {
        let world = try await clockedWorld()
        let (a, b) = (world.macs[0], world.macs[1])
        try await world.copy("note", on: a)
        try await world.apply(world.publish(from: a), on: b)
        try world.setTitle("From B", of: "note", on: b)
        let edit = try await world.publish(from: b)
        try await world.copy("note", on: a)
        let recopy = try #require(try await world.publish(from: a).last)

        try await world.apply(edit, on: a)
        let again = try await world.publish(from: a)

        let restated = try #require(again.last)
        #expect(again.count == 1 && restated.stamp > recopy.stamp)
        #expect(try restated.decodeMetadata(SyncItemRecord.self).curation.customTitle == "From B")
        try await world.apply(again, on: b)
        #expect(try await world.publish(from: b).isEmpty)
        #expect(try world.clip("note", on: b)?.customTitle == "From B")
    }

    @Test("a delete, an edit and a re-copy on three devices end the same on all of them")
    func whenDeletedEditedAndCopiedAgain_thenAllThreeAgree() async throws {
        let world = try await clockedWorld()
        let (a, b, c) = (world.macs[0], world.macs[1], world.macs[2])
        try await world.copy("note", on: a)
        let first = try await world.publish(from: a)
        try await world.apply(first, on: b)
        try await world.apply(first, on: c)
        world.tick()
        try await b.service.deleteItem(id: #require(try world.clip("note", on: b)).id)
        let deletion = try await world.publish(from: b)
        try world.setTitle("From C", of: "note", on: c)
        let edit = try await world.publish(from: c)
        try await world.copy("note", on: a)
        let recopy = try await world.publish(from: a)

        try await world.apply(recopy, on: b)
        try await world.apply(edit, on: b)
        try await world.apply(edit + deletion, on: a)
        try await world.apply(deletion + recopy, on: c)
        for _ in 0..<2 {
            let sent = try await [world.publish(from: a), world.publish(from: b), world.publish(from: c)]
                .flatMap(\.self)
            for mac in [a, b, c] {
                try await world.apply(sent, on: mac)
            }
        }

        for mac in [a, b, c] {
            #expect(try world.clip("note", on: mac)?.customTitle == "From C")
            #expect(try await world.publish(from: mac).isEmpty)
        }
    }

    @Test("a clip never copied again keeps the fingerprint it had, so an update sends nothing")
    func whenNeverCopiedAgain_thenTheFingerprintIsUnchanged() {
        let item = ClipboardItem(
            type: .text, previewText: "a", contentHash: "h", byteSize: 1, deviceID: "a", sequenceNumber: 1
        )
        let before = item.syncFingerprintValue()
        item.bringToFront(at: .now)
        #expect(item.syncFingerprintValue() == before)
        item.noteCopiedAgain(at: .now)
        #expect(item.syncFingerprintValue() != before)
    }
}
