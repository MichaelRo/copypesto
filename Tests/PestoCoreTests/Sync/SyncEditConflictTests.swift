// SPDX-License-Identifier: MIT
import Foundation
import SwiftData
import Testing
@testable import PestoCore

@Suite("Concurrent text and note edits preserve both versions across all arrival orders (ADR 0017)", .serialized)
@MainActor
struct SyncEditConflictTests {
    @Test("SyncVersionVector enforces maxEntries, device-ID validation, causal ordering, and deterministic IDs")
    func whenVersionVectorsComparedAndMerged_thenBoundsAndOrderHold() throws {
        var oversized: [String: UInt64] = ["../bad": 99, "": 5, "zero-val": 0]
        for index in 0..<40 {
            oversized["dev-\(index)"] = UInt64(index + 1)
        }
        let cleaned = SyncVersionVector.sanitized(oversized)
        #expect(cleaned.count == SyncVersionVector.maxEntries)
        #expect(cleaned["../bad"] == nil)
        #expect(cleaned[""] == nil)
        #expect(cleaned["zero-val"] == nil)
        #expect(cleaned["dev-39"] == 40)

        #expect(SyncVersionVector.compare(["a": 1], ["a": 1]) == .equal)
        #expect(SyncVersionVector.compare(["a": 1], ["a": 2]) == .before)
        #expect(SyncVersionVector.compare(["a": 1, "b": 1], ["a": 1]) == .after)
        #expect(SyncVersionVector.compare(["a": 1], ["b": 1]) == .concurrent)

        let merged = SyncVersionVector.merged(["a": 2, "b": 1], ["a": 1, "b": 3, "c": 1])
        #expect(merged == ["a": 2, "b": 3, "c": 1])

        let originalID = try #require(UUID(uuidString: "11111111-2222-3333-4444-555555555555"))
        let stamp = SyncStamp(wallMillis: 1_800_000_000_000, counter: 3, deviceID: "mac-a")
        let id1 = SyncVersionVector.conflictCopyID(originalID: originalID, losingEdit: stamp)
        let id2 = SyncVersionVector.conflictCopyID(originalID: originalID, losingEdit: stamp)
        #expect(id1 == id2)
        #expect(id1 != originalID)

        let mergedNote = SyncVersionVector.mergeNotes(winning: "B note", losing: "A note")
        #expect(mergedNote == "A note\n\n---\nB note")
        #expect(SyncVersionVector.mergeNotes(winning: mergedNote, losing: "A note") == mergedNote)
        #expect(SyncVersionVector.mergeNotes(winning: "A note", losing: mergedNote) == mergedNote)
        // Pinned local increment survives even a full 32-entry vector with higher counts.
        var full: [String: UInt64] = [:]
        for index in 0..<SyncVersionVector.maxEntries {
            full["peer-\(index)"] = 10
        }
        let inc = SyncVersionVector.incremented(full, for: "local-dev")
        #expect(inc.count == SyncVersionVector.maxEntries)
        #expect(inc["local-dev"] == 1)
    }

    @Test("two devices editing the same clip concurrently preserve the losing text as one deterministic conflict copy")
    func whenTwoDevicesEditConcurrently_thenConflictCopyIsPreservedOnceOnBoth() async throws {
        let world = try SyncWorld(["mac-a", "mac-b"])
        let (macA, macB) = (world.macs[0], world.macs[1])
        try await world.copy("shared draft", on: macA)
        try world.setTitle("Spec", of: "shared draft", on: macA)
        try await world.apply(world.publish(from: macA), on: macB)
        let originalID = try #require(try world.clip("shared draft", on: macA)?.id)

        world.tick()
        #expect(try await macA.service.updateText(id: originalID, text: "draft from Mac A") == .saved)
        world.tick()
        #expect(try await macB.service.updateText(id: originalID, text: "draft from Mac B") == .saved)

        let recordsA = try await world.publish(from: macA)
        let recordsB = try await world.publish(from: macB)
        try await world.apply(recordsB, on: macA)
        try await world.apply(recordsA, on: macB)

        // Single-emitter rule: only Mac A (loser) emits the conflict copy; Mac B emits nothing.
        let followUpA = try await world.publish(from: macA)
        let followUpB = try await world.publish(from: macB)
        #expect(followUpA.count { $0.kind == .item } == 1)
        #expect(followUpB.isEmpty)

        // Re-applying follow-up on Mac B is idempotent and produces no duplicate copy.
        try await world.apply(followUpA, on: macB)

        let clipsA = try world.clips(on: macA)
        let clipsB = try world.clips(on: macB)
        #expect(clipsA.count == 2)
        #expect(clipsB.count == 2)
        #expect(Set(clipsA.map(\.id)) == Set(clipsB.map(\.id)))
        #expect(try #require(clipsA.first { $0.id == originalID }).blob?.decryptedText() == "draft from Mac B")
        #expect(try #require(clipsB.first { $0.id == originalID }).blob?.decryptedText() == "draft from Mac B")
        let copyA = try #require(clipsA.first { $0.id != originalID })
        let copyB = try #require(clipsB.first { $0.id != originalID })
        #expect(copyA.id == copyB.id)
        #expect(copyA.blob?.decryptedText() == "draft from Mac A")
        #expect(copyB.blob?.decryptedText() == "draft from Mac A")
        #expect(copyA.customTitle == "Spec (Conflict copy)")
    }

    @Test("three devices editing concurrently converge to the same three clips across all six arrival orders")
    func whenThreeDevicesEditConcurrently_thenAllSixArrivalOrdersConverge() async throws {
        let baseWorld = try SyncWorld(["mac-a", "mac-b", "mac-c"])
        let (macA, macB, macC) = (baseWorld.macs[0], baseWorld.macs[1], baseWorld.macs[2])
        try await baseWorld.copy("initial text", on: macA)
        let seed = try await baseWorld.publish(from: macA)
        try await baseWorld.apply(seed, on: macB)
        try await baseWorld.apply(seed, on: macC)
        let originalID = try #require(try baseWorld.clip("initial text", on: macA)?.id)

        baseWorld.tick()
        #expect(try await macA.service.updateText(id: originalID, text: "edit A") == .saved)
        baseWorld.tick()
        #expect(try await macB.service.updateText(id: originalID, text: "edit B") == .saved)
        baseWorld.tick()
        #expect(try await macC.service.updateText(id: originalID, text: "edit C") == .saved)

        let recA = try await baseWorld.publish(from: macA)
        let recB = try await baseWorld.publish(from: macB)
        let recC = try await baseWorld.publish(from: macC)

        let permutations: [[[SyncRecord]]] = [
            [recA, recB, recC],
            [recA, recC, recB],
            [recB, recA, recC],
            [recB, recC, recA],
            [recC, recA, recB],
            [recC, recB, recA]
        ]

        var expectedByID: [UUID: String]?
        for (index, order) in permutations.enumerated() {
            let observerWorld = try SyncWorld(["obs-\(index)"])
            let observer = observerWorld.macs[0]
            try await observerWorld.apply(seed, on: observer)
            for batch in order {
                try await observerWorld.apply(batch, on: observer)
            }
            let byID = try Dictionary(uniqueKeysWithValues: observerWorld.clips(on: observer).map {
                ($0.id, $0.blob?.decryptedText() ?? "")
            })
            #expect(byID.count == 3, "permutation \(index) should hold winner plus two conflict copies")
            #expect(byID[originalID] == "edit C")
            #expect(Set(byID.values) == ["edit A", "edit B", "edit C"])
            if let expected = expectedByID {
                #expect(byID == expected, "permutation \(index) diverged")
            } else {
                expectedByID = byID
            }
        }
    }

    @Test("sequential edits never create a conflict copy")
    func whenEditsAreSequential_thenNoConflictCopyIsCreated() async throws {
        let world = try SyncWorld(["mac-a", "mac-b"])
        let (macA, macB) = (world.macs[0], world.macs[1])
        try await world.copy("v0", on: macA)
        try await world.apply(world.publish(from: macA), on: macB)
        let id = try #require(try world.clip("v0", on: macA)?.id)

        world.tick()
        #expect(try await macA.service.updateText(id: id, text: "v1") == .saved)
        try await world.apply(world.publish(from: macA), on: macB)

        world.tick()
        #expect(try await macB.service.updateText(id: id, text: "v2") == .saved)
        try await world.apply(world.publish(from: macB), on: macA)

        #expect(try world.clips(on: macA).count == 1)
        #expect(try world.clips(on: macB).count == 1)
        #expect(try world.clips(on: macA).first?.blob?.decryptedText() == "v2")
    }

    @Test("a conflict copy deleted before its author emits it is never resurrected")
    func whenConflictCopyDeletedBeforeAuthorEmits_thenTombstonePreventsResurrection() async throws {
        let world = try SyncWorld(["mac-a", "mac-b"])
        let (macA, macB) = (world.macs[0], world.macs[1])
        try await world.copy("base", on: macA)
        try await world.apply(world.publish(from: macA), on: macB)
        let id = try #require(try world.clip("base", on: macA)?.id)

        world.tick()
        #expect(try await macA.service.updateText(id: id, text: "alpha") == .saved)
        world.tick()
        #expect(try await macB.service.updateText(id: id, text: "beta") == .saved)

        let recordsA = try await world.publish(from: macA)
        let recordsB = try await world.publish(from: macB)

        // Mac B sees A's losing edit, materializes the conflict copy locally, and deletes it before Mac A syncs.
        try await world.apply(recordsA, on: macB)
        let conflictID = try #require(try world.clips(on: macB).first { $0.id != id }?.id)
        world.tick()
        try await macB.service.deleteItems(ids: [conflictID], reason: .user)
        #expect(try world.clips(on: macB).count == 1)

        // Now Mac A receives B's edit and emits the conflict copy under its losingEdit stamp.
        try await world.apply(recordsB, on: macA)
        let emittedConflict = try await world.publish(from: macA)
        try await world.apply(emittedConflict, on: macB)

        // Mac B's newer deletion tombstone must win: conflict copy stays deleted.
        #expect(try world.clips(on: macB).count == 1)
        #expect(try world.clips(on: macB).first?.id == id)
    }

    @Test("conflict copies preserve local covering and collection membership without weakening security")
    func whenCoveredClipHasConcurrentEdit_thenConflictCopyStaysCoveredAndInCollection() async throws {
        let world = try SyncWorld(["mac-a", "mac-b"])
        let (macA, macB) = (world.macs[0], world.macs[1])
        try await world.copy("sensitive notes", on: macA)
        let collectionID = UUID()
        do {
            let ctx = ModelContext(macA.container)
            let board = Pinboard(
                id: collectionID, name: "Private", symbolName: "lock", colorHex: "#2F8B4C", sortOrder: 0
            )
            ctx.insert(board)
            let clip = try #require(try ctx.fetch(FetchDescriptor<ClipboardItem>()).first)
            clip.collectionID = collectionID
            try ctx.saveOrRollback()
        }
        try await world.apply(world.publish(from: macA), on: macB)
        let id = try #require(try world.clip("sensitive notes", on: macA)?.id)

        // Mac A marks the clip Always Covered locally before editing.
        do {
            let ctx = ModelContext(macA.container)
            let clip = try #require(try ctx.fetch(FetchDescriptor<ClipboardItem>()).first { $0.id == id })
            clip.updateMetadata { $0.alwaysCovered = true }
            clip.isNSFW = true
            try ctx.saveOrRollback()
        }

        world.tick()
        #expect(try await macA.service.updateText(id: id, text: "covered edit A") == .saved)
        world.tick()
        #expect(try await macB.service.updateText(id: id, text: "edit B") == .saved)

        let recordsB = try await world.publish(from: macB)
        try await world.apply(recordsB, on: macA)

        let copy = try #require(try world.clips(on: macA).first { $0.id != id })
        #expect(copy.isAlwaysCovered)
        #expect(copy.isNSFW)
        #expect(copy.collectionID == collectionID)
    }

    @Test("older v1.13.0 records without version vectors fall back cleanly to LWW without spurious conflict copies")
    func whenLegacyRecordWithoutVersionVectorsArrives_thenLWWAppliesWithoutConflictCopy() async throws {
        let world = try SyncWorld(["mac-a", "mac-b"])
        let (macA, macB) = (world.macs[0], world.macs[1])
        try await world.copy("start", on: macA)
        try await world.apply(world.publish(from: macA), on: macB)
        let id = try #require(try world.clip("start", on: macA)?.id)

        world.tick()
        #expect(try await macA.service.updateText(id: id, text: "edited on A") == .saved)

        // Simulate a legacy v1.13.0 peer record (nil textVersions & textEdited) with a later stamp.
        world.tick()
        let legacyPayload = Data("edited on legacy peer".utf8)
        let legacyMeta = SyncItemRecord(
            id: id, plainHash: legacyPayload.sha256Hex, mimeType: "public.utf8-plain-text", timestamp: world.time.now
        )
        let legacyRecord = try SyncRecord(
            kind: .item, sequence: 1, stamp: macB.clock.next(),
            metadata: SyncRecord.encode(legacyMeta), payload: legacyPayload
        )

        try await world.apply([legacyRecord], on: macA)
        #expect(try world.clips(on: macA).count == 1)
        #expect(try world.clips(on: macA).first?.blob?.decryptedText() == "edited on legacy peer")
    }

    @Test("concurrent userNote edits merge deterministically in place across both arrival orders")
    func whenTwoDevicesEditUserNoteConcurrently_thenNotesMergeDeterministically() async throws {
        let world = try SyncWorld(["mac-a", "mac-b"])
        let (macA, macB) = (world.macs[0], world.macs[1])
        try await world.copy("same clip", on: macA)
        try await world.apply(world.publish(from: macA), on: macB)
        let id = try #require(try world.clip("same clip", on: macA)?.id)

        world.tick()
        do {
            let ctx = ModelContext(macA.container)
            let clip = try #require(try ctx.fetch(FetchDescriptor<ClipboardItem>()).first { $0.id == id })
            clip.userNote = "Note from Mac A"
            try ctx.saveOrRollback()
        }
        world.tick()
        do {
            let ctx = ModelContext(macB.container)
            let clip = try #require(try ctx.fetch(FetchDescriptor<ClipboardItem>()).first { $0.id == id })
            clip.userNote = "Note from Mac B"
            try ctx.saveOrRollback()
        }

        let recordsA = try await world.publish(from: macA)
        let recordsB = try await world.publish(from: macB)
        try await world.apply(recordsB, on: macA)
        try await world.apply(recordsA, on: macB)

        let noteA = try #require(try world.clips(on: macA).first?.userNote)
        let noteB = try #require(try world.clips(on: macB).first?.userNote)
        #expect(noteA == "Note from Mac A\n\n---\nNote from Mac B")
        #expect(noteA == noteB)
    }

    @Test("three devices editing userNote concurrently converge to identical notes across all six arrival orders")
    func whenThreeDevicesEditUserNoteConcurrently_thenAllSixOrdersConverge() async throws {
        let baseWorld = try SyncWorld(["mac-a", "mac-b", "mac-c"])
        let (macA, macB, macC) = (baseWorld.macs[0], baseWorld.macs[1], baseWorld.macs[2])
        try await baseWorld.copy("note host", on: macA)
        let seed = try await baseWorld.publish(from: macA)
        try await baseWorld.apply(seed, on: macB)
        try await baseWorld.apply(seed, on: macC)
        let id = try #require(try baseWorld.clip("note host", on: macA)?.id)

        for (mac, note) in [(macA, "Alpha"), (macB, "Beta"), (macC, "Gamma")] {
            baseWorld.tick()
            let ctx = ModelContext(mac.container)
            let clip = try #require(try ctx.fetch(FetchDescriptor<ClipboardItem>()).first { $0.id == id })
            clip.userNote = note
            try ctx.saveOrRollback()
        }

        let recA = try await baseWorld.publish(from: macA)
        let recB = try await baseWorld.publish(from: macB)
        let recC = try await baseWorld.publish(from: macC)
        let permutations: [[[SyncRecord]]] = [
            [recA, recB, recC], [recA, recC, recB], [recB, recA, recC],
            [recB, recC, recA], [recC, recA, recB], [recC, recB, recA]
        ]

        for (index, order) in permutations.enumerated() {
            let obsWorld = try SyncWorld(["obs-note-\(index)"])
            let obs = obsWorld.macs[0]
            try await obsWorld.apply(seed, on: obs)
            for batch in order {
                try await obsWorld.apply(batch, on: obs)
            }
            let note = try #require(try obsWorld.clips(on: obs).first?.userNote)
            #expect(note == "Alpha\n\n---\nBeta\n\n---\nGamma", "permutation \(index) diverged: \(note)")
        }
    }

    @Test("a peer pinning an older text version never rolls back a causally newer text edit")
    func whenPeerPinsOlderTextVersion_thenNewerTextAndPinBothSurvive() async throws {
        let world = try SyncWorld(["mac-a", "mac-b"])
        let (macA, macB) = (world.macs[0], world.macs[1])
        try await world.copy("v0", on: macA)
        let id = try #require(try world.clip("v0", on: macA)?.id)
        world.tick()
        #expect(try await macA.service.updateText(id: id, text: "v1") == .saved)
        try await world.apply(world.publish(from: macA), on: macB)

        // Mac A edits text to v2 (t=10); Mac B only pins v1 later (t=20).
        world.tick()
        #expect(try await macA.service.updateText(id: id, text: "v2") == .saved)
        world.tick()
        do {
            let ctx = ModelContext(macB.container)
            let clip = try #require(try ctx.fetch(FetchDescriptor<ClipboardItem>()).first { $0.id == id })
            clip.isPinned = true
            try ctx.saveOrRollback()
        }

        let recA = try await world.publish(from: macA)
        let recB = try await world.publish(from: macB)
        try await world.apply(recB, on: macA)
        try await world.apply(recA, on: macB)

        // Both devices must preserve Mac A's newer text "v2" AND Mac B's newer pin, with no spurious conflict copy.
        let clipA = try #require(try world.clips(on: macA).first { $0.id == id })
        let clipB = try #require(try world.clips(on: macB).first { $0.id == id })
        #expect(try world.clips(on: macA).count == 1)
        #expect(try world.clips(on: macB).count == 1)
        #expect(clipA.blob?.decryptedText() == "v2")
        #expect(clipB.blob?.decryptedText() == "v2")
        #expect(clipA.isPinned)
        #expect(clipB.isPinned)
    }

    @Test("a conflict copy never escapes a locked local collection even when the peer sent an unlocked collectionID")
    func whenLocalClipInLockedCollectionAndRemoteHasUnlockedCollection_thenConflictCopyStaysLocked() async throws {
        try await AppDefaults.withIsolatedStore {
            let world = try SyncWorld(["mac-a", "mac-b"])
            let (macA, macB) = (world.macs[0], world.macs[1])
            let lockedID = UUID()
            let unlockedID = UUID()
            AppDefaults.store.set(LockedCollections.toggle(lockedID, in: ""), forKey: Setting.lockedCollections.name)

            try await world.copy("secret draft", on: macA)
            let id = try #require(try world.clip("secret draft", on: macA)?.id)
            try await world.apply(world.publish(from: macA), on: macB)

            // Mac A files in lockedID; Mac B files in unlockedID and edits earlier (so Mac A wins, B is remote loser).
            do {
                let ctx = ModelContext(macB.container)
                let board = Pinboard(
                    id: unlockedID,
                    name: "Public",
                    symbolName: "folder",
                    colorHex: "#007AFF",
                    sortOrder: 0
                )
                ctx.insert(board)
                let clip = try #require(try ctx.fetch(FetchDescriptor<ClipboardItem>()).first { $0.id == id })
                clip.collectionID = unlockedID
                try ctx.saveOrRollback()
            }
            world.tick()
            #expect(try await macB.service.updateText(id: id, text: "loser from B") == .saved)

            do {
                let ctx = ModelContext(macA.container)
                let board = Pinboard(id: lockedID, name: "Vault", symbolName: "lock", colorHex: "#FF3B30", sortOrder: 0)
                ctx.insert(board)
                let clip = try #require(try ctx.fetch(FetchDescriptor<ClipboardItem>()).first { $0.id == id })
                clip.collectionID = lockedID
                try ctx.saveOrRollback()
            }
            world.tick()
            #expect(try await macA.service.updateText(id: id, text: "winner from A") == .saved)

            try await world.apply(world.publish(from: macB), on: macA)

            let copy = try #require(try world.clips(on: macA).first { $0.id != id })
            #expect(copy.collectionID == lockedID)
        }
    }

    @Test("undoing a text edit advances textVersions instead of rolling the causal vector backward")
    func whenTextEditIsUndone_thenTextVersionVectorAdvances() async throws {
        let world = try SyncWorld(["mac-a"])
        let macA = world.macs[0]
        try await world.copy("original", on: macA)
        let id = try #require(try world.clip("original", on: macA)?.id)

        world.tick()
        #expect(try await macA.service.updateText(id: id, text: "edited") == .saved)
        let vAfterEdit = try #require(try world.clips(on: macA).first?.metadata.textVersions?["mac-a"])
        #expect(vAfterEdit == 1)

        world.tick()
        #expect(try await macA.service.undo() != nil)
        let vAfterUndo = try #require(try world.clips(on: macA).first?.metadata.textVersions?["mac-a"])
        #expect(vAfterUndo == 2)
        #expect(try world.clips(on: macA).first?.blob?.decryptedText() == "original")
    }

    @Test("SyncRecordCoalescer preserves text and note version vectors across intermediate curation edits")
    func whenCoalescingItemEdits_thenCausalVectorsArePreserved() throws {
        let id = UUID()
        let stamp1 = SyncStamp(wallMillis: 1_800_000_001_000, counter: 1, deviceID: "mac-a")
        let stamp2 = SyncStamp(wallMillis: 1_800_000_002_000, counter: 1, deviceID: "mac-a")

        var meta1 = SyncItemRecord(id: id, plainHash: "h1", mimeType: "public.utf8-plain-text", timestamp: .now)
        meta1.textEdited = stamp1
        meta1.textVersions = ["mac-a": 1]
        meta1.curation.noteEdited = stamp1
        meta1.curation.noteVersions = ["mac-a": 1]

        var meta2 = SyncItemRecord(id: id, plainHash: "h1", mimeType: "public.utf8-plain-text", timestamp: .now)
        meta2.curation.isPinned = true

        let r1 = try SyncRecord(kind: .item, sequence: 1, stamp: stamp1, metadata: SyncRecord.encode(meta1))
        let r2 = try SyncRecord(kind: .item, sequence: 2, stamp: stamp2, metadata: SyncRecord.encode(meta2))

        let coalesced = SyncRecordCoalescer.coalesce([r1, r2])
        #expect(coalesced.count == 1)
        let finalMeta = try coalesced[0].decodeMetadata(SyncItemRecord.self)
        #expect(finalMeta.curation.isPinned)
        #expect(finalMeta.textEdited == stamp1)
        #expect(finalMeta.textVersions == ["mac-a": 1])
        #expect(finalMeta.curation.noteEdited == stamp1)
        #expect(finalMeta.curation.noteVersions == ["mac-a": 1])
    }
}

extension SyncEditConflictTests {
    @Test("first text edit concurrent with a curation-only edit on a peer is applied without being dropped")
    func whenFirstTextEditConcurrentWithCurationOnlyEdit_thenTextEditApplies() async throws {
        let world = try SyncWorld(["mac-a", "mac-b"])
        let (macA, macB) = (world.macs[0], world.macs[1])
        try await world.copy("draft", on: macA)
        try await world.apply(world.publish(from: macA), on: macB)
        let id = try #require(try world.clip("draft", on: macA)?.id)

        // Mac A makes the first text edit (textVersions = {mac-a: 1}).
        world.tick()
        #expect(try await macA.service.updateText(id: id, text: "edited on A") == .saved)

        // Mac B only pins the clip (newer changeClock, empty textVersions = {}).
        world.tick()
        do {
            let ctx = ModelContext(macB.container)
            let clip = try #require(try ctx.fetch(FetchDescriptor<ClipboardItem>()).first { $0.id == id })
            clip.isPinned = true
            try ctx.saveOrRollback()
        }

        let recordsA = try await world.publish(from: macA)
        let recordsB = try await world.publish(from: macB)

        try await world.apply(recordsA, on: macB)
        try await world.apply(recordsB, on: macA)

        // Both devices must converge to the edited text AND pinned state, with no spurious conflict copy.
        #expect(try world.clips(on: macA).count == 1)
        #expect(try world.clips(on: macB).count == 1)
        #expect(try world.clips(on: macA).first?.blob?.decryptedText() == "edited on A")
        #expect(try world.clips(on: macB).first?.blob?.decryptedText() == "edited on A")
        #expect(try world.clips(on: macA).first?.isPinned == true)
        #expect(try world.clips(on: macB).first?.isPinned == true)
    }

    @Test("first note edit concurrent with a curation-only edit on a peer is applied cleanly")
    func whenFirstNoteEditConcurrentWithPinEdit_thenNoteEditApplies() async throws {
        let world = try SyncWorld(["mac-a", "mac-b"])
        let (macA, macB) = (world.macs[0], world.macs[1])
        try await world.copy("invoice", on: macA)
        try await world.apply(world.publish(from: macA), on: macB)
        let id = try #require(try world.clip("invoice", on: macA)?.id)

        world.tick()
        do {
            let ctx = ModelContext(macA.container)
            let clip = try #require(try ctx.fetch(FetchDescriptor<ClipboardItem>()).first { $0.id == id })
            clip.userNote = "paid in full"
            try ctx.saveOrRollback()
        }
        world.tick()
        do {
            let ctx = ModelContext(macB.container)
            let clip = try #require(try ctx.fetch(FetchDescriptor<ClipboardItem>()).first { $0.id == id })
            clip.isPinned = true
            try ctx.saveOrRollback()
        }

        let recordsA = try await world.publish(from: macA)
        let recordsB = try await world.publish(from: macB)
        try await world.apply(recordsA, on: macB)
        try await world.apply(recordsB, on: macA)

        #expect(try world.clips(on: macA).first?.userNote == "paid in full")
        #expect(try world.clips(on: macB).first?.userNote == "paid in full")
        #expect(try world.clips(on: macA).first?.isPinned == true)
        #expect(try world.clips(on: macB).first?.isPinned == true)
    }

    @Test("undoing a text edit preserves a userNote that synced after the edit")
    func whenTextEditIsUndoneAfterSyncedNote_thenNoteIsPreserved() async throws {
        let world = try SyncWorld(["mac-a", "mac-b"])
        let (macA, macB) = (world.macs[0], world.macs[1])
        try await world.copy("original", on: macA)
        try await world.apply(world.publish(from: macA), on: macB)
        let id = try #require(try world.clip("original", on: macA)?.id)

        world.tick()
        #expect(try await macA.service.updateText(id: id, text: "edited") == .saved)
        world.tick()
        do {
            let ctx = ModelContext(macB.container)
            let clip = try #require(try ctx.fetch(FetchDescriptor<ClipboardItem>()).first { $0.id == id })
            clip.userNote = "synced note from B"
            try ctx.saveOrRollback()
        }
        try await world.apply(world.publish(from: macB), on: macA)

        world.tick()
        #expect(try await macA.service.undo() != nil)
        let clip = try #require(try world.clips(on: macA).first)
        #expect(clip.blob?.decryptedText() == "original")
        #expect(clip.userNote == "synced note from B")
    }

    @Test("mergeNotes is commutative regardless of surrounding whitespace and caps length")
    func whenMergeNotesGivenWhitespaceVariantsAndLongNotes_thenCommutativeAndBounded() throws {
        let a = "  alpha note  "
        let b = "beta note\n"
        #expect(
            SyncVersionVector.mergeNotes(winning: a, losing: b)
                == SyncVersionVector.mergeNotes(winning: b, losing: a)
        )
        #expect(SyncVersionVector.mergeNotes(winning: "same", losing: "  same  ") == "same")

        let longA = String(repeating: "a", count: 12_000)
        let longB = String(repeating: "b", count: 12_000)
        let merged = try #require(SyncVersionVector.mergeNotes(winning: longA, losing: longB))
        #expect(merged.count <= 16_384)
    }
}
