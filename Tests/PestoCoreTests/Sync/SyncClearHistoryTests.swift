// SPDX-License-Identifier: MIT
import Foundation
import SwiftData
import Testing
@testable import PestoCore

@Suite("Clear History reaches the synced devices", .serialized)
@MainActor
struct SyncClearHistoryTests {
    private func pin(_ text: String, _ isPinned: Bool = true, on mac: SyncWorld.Mac, world: SyncWorld) throws {
        world.tick()
        let context = ModelContext(mac.container)
        let item = try #require(try context.fetch(FetchDescriptor<ClipboardItem>())
            .first { $0.blob?.decryptedText() == text })
        item.isPinned = isPinned
        try context.saveOrRollback()
    }

    private func texts(on mac: SyncWorld.Mac, world: SyncWorld) throws -> [String] {
        try world.clips(on: mac).compactMap { $0.blob?.decryptedText() }.sorted()
    }

    private func clear(_ mac: SyncWorld.Mac, world: SyncWorld, everywhere: Bool = true) async throws {
        world.tick()
        try await mac.service.clearNonPinned(in: .all, clearsSyncedDevices: everywhere)
    }

    @Test("a clear on one device empties the other and leaves what is pinned")
    func whenCleared_thenTheOtherDeviceDropsTheSameClips() async throws {
        let world = try SyncWorld()
        let (a, b) = (world.macs[0], world.macs[1])
        try await world.copy("one", on: a)
        try await world.copy("kept", on: a)
        try pin("kept", on: a, world: world)
        try await world.apply(world.publish(from: a), on: b)

        try await clear(a, world: world)
        try await world.apply(world.publish(from: a), on: b)

        #expect(try texts(on: a, world: world) == ["kept"])
        #expect(try texts(on: b, world: world) == ["kept"])
    }

    @Test("a clip both devices copied by themselves goes on both")
    func whenBothCopiedTheSameText_thenTheClearTakesBoth() async throws {
        let world = try SyncWorld()
        let (a, b) = (world.macs[0], world.macs[1])
        try await world.copy("shared", on: b)
        try await world.copy("shared", on: a)
        try await world.apply(world.publish(from: a), on: b)

        try await clear(a, world: world)
        try await world.apply(world.publish(from: a), on: b)

        #expect(try texts(on: b, world: world).isEmpty)
    }

    @Test("a clip pinned on the other device before the clear arrived stays there and comes back")
    func whenThePeerPinnedIt_thenItStaysAndReturns() async throws {
        let world = try SyncWorld()
        let (a, b) = (world.macs[0], world.macs[1])
        try await world.copy("plans", on: a)
        try await world.apply(world.publish(from: a), on: b)
        try pin("plans", on: b, world: world)

        try await clear(a, world: world)
        try await world.apply(world.publish(from: a), on: b)
        #expect(try texts(on: b, world: world) == ["plans"])

        try await world.apply(world.publish(from: b), on: a)
        #expect(try world.clip("plans", on: a)?.isPinned == true)
    }

    @Test("a clip unpinned and then cleared goes on every device, also where the unpinning never arrived")
    func whenUnpinnedThenCleared_thenNoOldPinBringsItBack() async throws {
        let world = try SyncWorld()
        let (a, b, c) = (world.macs[0], world.macs[1], world.macs[2])
        try await world.copy("plans", on: a)
        try await world.copy("plans", on: c)
        try pin("plans", on: a, world: world)
        let pinned = try await world.publish(from: a)
        for mac in [b, c] {
            try await world.apply(pinned, on: mac)
            #expect(try world.clip("plans", on: mac)?.isPinned == true)
        }

        try pin("plans", false, on: a, world: world)
        try await clear(a, world: world)
        let cleared = try await world.publish(from: a)
        for mac in [b, c] {
            try await world.apply(cleared, on: mac)
            #expect(try texts(on: mac, world: world).isEmpty)
            #expect(try await !world.publish(from: mac).contains { $0.kind == .item })
        }
    }

    @Test("a clear or a delete leaves a clip that was one with it once and has words of its own now", arguments: [
        true, false
    ])
    func whenATwinWasEditedApart_thenItStays(clears: Bool) async throws {
        let world = try SyncWorld()
        let (a, b) = (world.macs[0], world.macs[1])
        try await world.copy("foo", on: a)
        try await world.copy("foo", on: b)
        try await world.apply(world.publish(from: b), on: a)
        let twin = try #require(try world.clip("foo", on: b)).id
        world.tick()
        _ = try await b.service.updateText(id: twin, text: "foo bar")
        try await world.apply(world.publish(from: b), on: a)
        try pin("foo bar", on: a, world: world)
        #expect(try texts(on: a, world: world) == ["foo", "foo bar"])
        try await world.apply(world.publish(from: a), on: b)

        let id = try #require(try world.clip("foo", on: a)).id
        if clears { try await clear(a, world: world) } else { try await a.service.deleteItem(id: id) }
        let deletions = try await world.publish(from: a)
        #expect(try deletions.map { try $0.decodeMetadata(SyncTombstoneRecord.self).id } == [id])
        try await world.apply(deletions, on: b)

        #expect(try texts(on: a, world: world) == ["foo bar"])
        #expect(try texts(on: b, world: world) == ["foo bar"])
    }

    @Test("a clip kept against a clear does not undo an edit a third device made after that clear")
    func whenKeptAgainstAClear_thenALaterEditStillWins() async throws {
        let world = try SyncWorld()
        let (a, b, c) = (world.macs[0], world.macs[1], world.macs[2])
        try await world.copy("plans", on: a)
        let first = try await world.publish(from: a)
        for mac in [b, c] {
            try await world.apply(first, on: mac)
        }
        try pin("plans", on: b, world: world)
        try await clear(a, world: world)
        let cleared = try await world.publish(from: a)
        try world.setTitle("From C", of: "plans", on: c)
        let edit = try await world.publish(from: c)

        try await world.apply(cleared, on: b)
        try await world.apply(world.publish(from: b), on: c)
        try await world.apply(edit, on: b)

        #expect(try world.clip("plans", on: b)?.customTitle == "From C")
        #expect(try world.clip("plans", on: c)?.customTitle == "From C")
    }

    @Test("a copy made on the other device after the clear stays")
    func whenCopiedAfterTheClear_thenItStays() async throws {
        let world = try SyncWorld()
        let (a, b) = (world.macs[0], world.macs[1])
        try await world.copy("again", on: a)
        try await world.apply(world.publish(from: a), on: b)

        try await clear(a, world: world)
        try await world.copy("again", on: b)
        try await world.apply(world.publish(from: a), on: b)
        #expect(try texts(on: b, world: world) == ["again"])

        try await world.apply(world.publish(from: b), on: a)
        #expect(try texts(on: a, world: world) == ["again"])
    }

    @Test("the lock's and quit's own clearing, and age, stay on this device")
    func whenClearedAutomatically_thenNothingIsSent() async throws {
        let world = try SyncWorld()
        let a = world.macs[0]
        try await world.copy("old", on: a)
        try await world.copy("older", on: a)
        try await world.publish(from: a)

        let old = try #require(try world.clip("old", on: a)).id
        try await a.service.deleteItems(ids: [old], reason: .retention)
        try await clear(a, world: world, everywhere: false)

        #expect(try await world.publish(from: a).isEmpty)
    }

    @Test("clips the other device never sent are its own and stay")
    func whenThePeerKeptAClipToItself_thenTheClearDoesNotTouchIt() async throws {
        let world = try SyncWorld()
        let (a, b) = (world.macs[0], world.macs[1])
        try await world.copy("from a", on: a)
        try await world.apply(world.publish(from: a), on: b)
        try await world.copy("only b", on: b)

        try await clear(a, world: world)
        try await world.apply(world.publish(from: a), on: b)

        #expect(try texts(on: b, world: world) == ["only b"])
    }

    @Test("an ordinary delete still wins over a clear: a restore keeps that clip away")
    func whenDeletedByHandThenCleared_thenTheDeletionStaysDeliberate() async throws {
        let world = try SyncWorld()
        let (a, b) = (world.macs[0], world.macs[1])
        try await world.copy("by hand", on: a)
        try await world.copy("cleared", on: a)
        try await world.apply(world.publish(from: a), on: b)
        let deliberate = try #require(try world.clip("by hand", on: a)).id
        let swept = try #require(try world.clip("cleared", on: a)).id
        world.tick()
        try await a.service.deleteItem(id: deliberate)
        try await clear(a, world: world)
        try await world.apply(world.publish(from: a), on: b)

        for mac in [a, b] {
            let kept = try StorageService.deliberatelyDeletedIDs(in: ModelContext(mac.container))
            #expect(kept.contains(deliberate))
            #expect(!kept.contains(swept))
        }
    }

    @Test("an older Pesto reads the clear as an ordinary deletion")
    func whenAnOlderVersionReadsIt_thenItIsADeletion() throws {
        struct Shipped: Decodable { let id: UUID
            let kind: SyncTombstoneRecord.Kind
            let plainHash: String?
        }
        let id = UUID()
        let data = try SyncRecord.encode(SyncTombstoneRecord(id: id, kind: .item, plainHash: "h", cleared: true))
        let read = try JSONDecoder().decode(Shipped.self, from: data)
        #expect(read.id == id && read.kind == .item && read.plainHash == "h")
        let single = try SyncRecord.encode(SyncTombstoneRecord(id: id, kind: .item))
        #expect(try !#require(String(bytes: single, encoding: .utf8)).contains("cleared"))
    }

    @Test("stamps handed out together stay in order, never repeat, and hold after a restart")
    func whenManyStampsAreTaken_thenTheyFollowEachOther() {
        let defaults = ThrowawayDefaults.make()
        let time = TimeBox()
        let clock = SyncClock(deviceID: "a", defaults: defaults, now: { time.now })
        let before = clock.next()

        let stamps = clock.next(500)
        let after = SyncClock(deviceID: "a", defaults: defaults, now: { time.now }).next()

        let all = [before] + stamps + [after]
        #expect(stamps.count == 500)
        #expect(zip(all, all.dropFirst()).allSatisfy { $0 < $1 })
        #expect(clock.next(0).isEmpty)
    }

    @Test("a clear or a delete names no text that turned secret here after the clip was synced")
    func whenAReceivedClipBecameASecret_thenItsDeletionCarriesNoHash() async throws {
        for clears in [true, false] {
            let world = try SyncWorld()
            let (a, b) = (world.macs[0], world.macs[1])
            try await world.copy("plain words", on: a)
            try await world.apply(world.publish(from: a), on: b)
            let id = try #require(try world.clip("plain words", on: b)).id
            world.tick()
            _ = try await b.service.updateText(id: id, text: "4111 1111 1111 1111")
            try await world.publish(from: b)

            if clears { try await clear(b, world: world) } else { try await b.service.deleteItem(id: id) }

            let deletions = try await world.publish(from: b).filter { $0.kind == .tombstone }
            #expect(deletions.count == 1)
            #expect(try deletions.allSatisfy { try $0.decodeMetadata(SyncTombstoneRecord.self).plainHash == nil })
        }
    }

    @Test("a received clip that became a secret while sync was off is deleted by its id alone")
    func whenItBecameASecretWithSyncOff_thenItsDeletionCarriesNoHash() async throws {
        let world = try SyncWorld()
        let (a, b) = (world.macs[0], world.macs[1])
        try await world.copy("plain words", on: a)
        try await world.apply(world.publish(from: a), on: b)
        let id = try #require(try world.clip("plain words", on: b)).id
        SyncJournal.disable(for: b.container)
        world.tick()
        _ = try await b.service.updateText(id: id, text: "4111 1111 1111 1111")
        SyncJournal.enable(for: b.container, clock: b.clock)

        try await clear(b, world: world)

        let deletions = try await world.publish(from: b).filter { $0.kind == .tombstone }
        #expect(!deletions.isEmpty)
        #expect(try deletions.allSatisfy { try $0.decodeMetadata(SyncTombstoneRecord.self).plainHash == nil })
    }

    @Test("a pinned clip this device never sent is kept by a clear elsewhere and still not sent")
    func whenAPrivatePinMatchesACleared_thenItStaysPrivate() async throws {
        let world = try SyncWorld()
        let (a, b) = (world.macs[0], world.macs[1])
        try await world.copy("same", on: a)
        try await world.publish(from: a)
        SyncJournal.disable(for: b.container)
        try await world.copy("same", on: b)
        try pin("same", on: b, world: world)
        SyncJournal.enable(for: b.container, clock: b.clock)

        try await clear(a, world: world)
        try await world.apply(world.log.filter { $0.kind == .tombstone } + world.publish(from: a), on: b)

        #expect(try texts(on: b, world: world) == ["same"])
        #expect(try await world.publish(from: b).isEmpty)
    }

    @Test("clips are read for their hash a few megabytes at a time")
    func whenClipsAreLarge_thenEachGroupStaysSmall() {
        let clips = [3, 3, 3, 9, 1, 1].enumerated().map { number, size in
            ClipboardItem(
                type: .image, previewText: "", contentHash: "\(number)", byteSize: size, deviceID: "a",
                sequenceNumber: Int64(number)
            )
        }
        #expect(StorageService.groups(of: clips, upTo: 8).map { $0.map(\.byteSize) } == [[3, 3], [3], [9], [1, 1]])
    }
}
