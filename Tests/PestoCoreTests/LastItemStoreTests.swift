// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore

@Suite("LastItemStore")
struct LastItemStoreTests {
    private func withIsolatedStore(_ body: (URL) throws -> Void) rethrows {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("pesto-test-last-item-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        try LastItemStore.$taskFileURL.withValue(url) {
            try body(url)
        }
    }

    @Test
    func write_roundTrip_restoresAllFields() throws {
        try withIsolatedStore { _ in
            let preview = "Hello, clipboard"
            let timestamp = Date(timeIntervalSinceReferenceDate: 123_456_789)

            LastItemStore.write(preview: preview, type: "text", timestamp: timestamp, sourceApp: "TextEdit")
            let item = try #require(LastItemStore.read())

            #expect(item.preview == preview)
            #expect(item.type == "text")
            #expect(item.sourceApp == "TextEdit")
            // ISO-8601 round-trip is accurate to the millisecond; 1-second tolerance is generous.
            #expect(abs(item.timestamp.timeIntervalSince(timestamp)) < 1)
        }
    }

    @Test
    func write_withNilSourceApp_roundTrips() throws {
        try withIsolatedStore { _ in
            LastItemStore.write(preview: "x", type: "url", timestamp: .now, sourceApp: nil)
            let item = try #require(LastItemStore.read())
            #expect(item.sourceApp == nil)
        }
    }

    @Test
    func read_whenFileAbsent_returnsNil() {
        withIsolatedStore { _ in
            #expect(LastItemStore.read() == nil)
        }
    }

    @Test
    func write_isAtomic_secondWriteOverwritesFirst() throws {
        try withIsolatedStore { _ in
            LastItemStore.write(preview: "first", type: "text", timestamp: .now, sourceApp: nil)
            LastItemStore.write(preview: "second", type: "text", timestamp: .now, sourceApp: nil)
            let item = try #require(LastItemStore.read())
            #expect(item.preview == "second")
        }
    }

    @Test
    func write_leavesTheFileOwnerOnly() throws {
        try withIsolatedStore { url in
            LastItemStore.write(preview: "x", type: "text", timestamp: .now, sourceApp: nil)
            LastItemStore.write(preview: "y", type: "text", timestamp: .now, sourceApp: nil)

            let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
            #expect((attributes[.posixPermissions] as? Int).map { $0 & 0o777 } == 0o600)
        }
    }

    // MARK: - Removal (the file kept the last clip's text after it was deleted or cleared)

    @Test
    func clear_removesTheFile() {
        withIsolatedStore { _ in
            LastItemStore.write(preview: "secret", type: "text", timestamp: .now, sourceApp: nil)

            LastItemStore.clear()

            #expect(LastItemStore.read() == nil)
        }
    }

    @Test
    func clearIfItemID_removesOnlyWhenTheStoredItemMatches() {
        withIsolatedStore { _ in
            let id = UUID()
            LastItemStore.write(id: id, preview: "secret", type: "text", timestamp: .now, sourceApp: nil)

            LastItemStore.clear(ifItemID: UUID())
            #expect(LastItemStore.read()?.preview == "secret", "a different item's deletion must not clear it")

            LastItemStore.clear(ifItemID: id)
            #expect(LastItemStore.read() == nil)
        }
    }

    @Test
    func read_restoresTheItemID() {
        withIsolatedStore { _ in
            let id = UUID()
            LastItemStore.write(id: id, preview: "x", type: "text", timestamp: .now, sourceApp: nil)
            #expect(LastItemStore.read()?.id == id)
        }
    }

    @Test
    func read_acceptsAFileWrittenBeforeIDsExisted() throws {
        try withIsolatedStore { url in
            let legacy = #"{"preview":"old","type":"text","timestamp":"2026-01-01T00:00:00Z"}"#
            try Data(legacy.utf8).write(to: url)

            let item = try #require(LastItemStore.read())

            #expect(item.preview == "old")
            #expect(item.id == nil)
        }
    }

    @Test("switching the lock on removes the plaintext last-item file")
    func whenLockSwitchedOn_thenFileRemoved() {
        withIsolatedStore { _ in
            LastItemStore.write(preview: "hello", type: "text", timestamp: .now, sourceApp: nil)
            #expect(LastItemStore.read() != nil)

            HistoryLockPolicy.lockWasSwitchedOn()

            #expect(LastItemStore.read() == nil)
        }
    }

    @Test("the command line reads nothing while the lock is on")
    func whenLockIsOn_thenCommandLineGetsNothing() {
        withIsolatedStore { _ in
            LastItemStore.write(preview: "hello", type: "text", timestamp: .now, sourceApp: nil)

            #expect(LastItemStore.read(lockIsOn: true) == nil)
            #expect(LastItemStore.read(lockIsOn: false)?.preview == "hello")
        }
    }

    @Test("LockCachePurge clears the plaintext last-item file")
    @MainActor
    func whenLockCachePurgeRuns_thenLastItemFileIsRemoved() {
        withIsolatedStore { _ in
            LastItemStore.write(preview: "IMPATIENT_CLIP_777", type: "text", timestamp: .now, sourceApp: "TextEdit")
            #expect(LastItemStore.read()?.preview == "IMPATIENT_CLIP_777")

            LockCachePurge.clearAll(clearGrace: false)

            #expect(LastItemStore.read() == nil)
        }
    }
}
