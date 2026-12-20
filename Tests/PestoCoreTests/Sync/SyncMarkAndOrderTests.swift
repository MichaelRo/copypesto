// SPDX-License-Identifier: MIT
import Foundation
import SwiftData
import Testing
@testable import PestoCore

@Suite("Sync preserves ClipMark transitions and copiedAt ordering across devices", .serialized)
@MainActor
struct SyncMarkAndOrderTests {
    private func setMark(_ text: String, _ mark: ClipMark?, on mac: SyncWorld.Mac, world: SyncWorld) throws {
        world.tick()
        let context = ModelContext(mac.container)
        let item = try #require(try context.fetch(FetchDescriptor<ClipboardItem>())
            .first { $0.blob?.decryptedText() == text })
        item.mark = mark
        try context.saveOrRollback()
    }

    @Test("changing a clip's mark through multiple colors and clearing it syncs cleanly across devices")
    func whenMarkChangesAndClears_thenDeviceBMatchesEachTransition() async throws {
        let world = try SyncWorld()
        let (a, b) = (world.macs[0], world.macs[1])

        try await world.copy("Quarterly review checklist", on: a)
        try setMark("Quarterly review checklist", .red, on: a, world: world)
        try await world.apply(world.publish(from: a), on: b)
        #expect(try world.clip("Quarterly review checklist", on: b)?.mark == .red)

        try setMark("Quarterly review checklist", .blue, on: a, world: world)
        try await world.apply(world.publish(from: a), on: b)
        #expect(try world.clip("Quarterly review checklist", on: b)?.mark == .blue)

        try setMark("Quarterly review checklist", nil, on: a, world: world)
        try await world.apply(world.publish(from: a), on: b)
        #expect(try world.clip("Quarterly review checklist", on: b)?.mark == nil)
    }

    @Test("copiedAt timestamps travel with synced clips so chronological order stays consistent across devices")
    func whenClipsSyncAcrossDevices_thenCopiedAtOrderMatches() async throws {
        let world = try SyncWorld()
        let (a, b) = (world.macs[0], world.macs[1])

        try await world.copy("First copied clip", on: a)
        world.tick()
        try await world.copy("Second copied clip", on: a)

        let firstA = try #require(try world.clip("First copied clip", on: a))
        let secondA = try #require(try world.clip("Second copied clip", on: a))
        #expect(secondA.copiedAt > firstA.copiedAt)

        try await world.apply(world.publish(from: a), on: b)
        let firstB = try #require(try world.clip("First copied clip", on: b))
        let secondB = try #require(try world.clip("Second copied clip", on: b))
        #expect(secondB.copiedAt > firstB.copiedAt)
        #expect(abs(firstB.copiedAt.timeIntervalSince(firstA.copiedAt)) < 1)
        #expect(abs(secondB.copiedAt.timeIntervalSince(secondA.copiedAt)) < 1)
    }
}
