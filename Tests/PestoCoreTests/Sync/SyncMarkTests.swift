// SPDX-License-Identifier: MIT
import Foundation
import SwiftData
import Testing
@testable import PestoCore

@Suite("Sync carries a clip's color mark", .serialized)
@MainActor
struct SyncMarkTests {
    private func mark(_ text: String, _ mark: ClipMark?, on mac: SyncWorld.Mac, world: SyncWorld) throws {
        world.tick()
        let context = ModelContext(mac.container)
        let item = try #require(try context.fetch(FetchDescriptor<ClipboardItem>())
            .first { $0.blob?.decryptedText() == text })
        item.mark = mark
        try context.saveOrRollback()
    }

    @Test("a mark made on one device arrives on the other, and so does taking it off")
    func whenMarkedAndCleared_thenBothTravel() async throws {
        let world = try SyncWorld()
        let (a, b) = (world.macs[0], world.macs[1])
        try await world.copy("hello", on: a)
        try await world.apply(world.publish(from: a), on: b)

        try mark("hello", .orange, on: a, world: world)
        try await world.apply(world.publish(from: a), on: b)
        #expect(try world.clip("hello", on: b)?.mark == .orange)

        try mark("hello", nil, on: a, world: world)
        try await world.apply(world.publish(from: a), on: b)
        #expect(try world.clip("hello", on: b)?.mark == nil)
    }

    @Test("a mark added in ten-color builds, teal, arrives on the other device unchanged")
    func whenMarkedTeal_thenItTravelsUnchanged() async throws {
        let world = try SyncWorld()
        let (a, b) = (world.macs[0], world.macs[1])
        try await world.copy("hello", on: a)

        try mark("hello", .teal, on: a, world: world)
        try await world.apply(world.publish(from: a), on: b)

        #expect(try world.clip("hello", on: b)?.mark == .teal)
        #expect(try world.clip("hello", on: b)?.mark?.rawValue == "teal")
    }

    @Test("a mark this version does not know survives an edit made here and goes back unchanged")
    func whenMarkIsUnknown_thenItSurvivesALocalEdit() async throws {
        let world = try SyncWorld()
        let (a, b) = (world.macs[0], world.macs[1])
        try await world.copy("hello", on: a)
        try mark("hello", ClipMark(rawValue: "ultraviolet"), on: a, world: world)
        try await world.apply(world.publish(from: a), on: b)

        try world.setTitle("Edited on B", of: "hello", on: b)
        try await world.apply(world.publish(from: b), on: a)

        #expect(try world.clip("hello", on: a)?.mark?.rawValue == "ultraviolet")
        #expect(try world.clip("hello", on: a)?.customTitle == "Edited on B")
    }

    @Test("a record written before marks existed reads as unmarked")
    func whenOldRecord_thenNoMark() throws {
        let json = Data(#"{"tags":[],"isPinned":false}"#.utf8)

        #expect(try JSONDecoder().decode(SyncCuration.self, from: json).mark == nil)
    }
}
