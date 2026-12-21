// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation
import SwiftData
import Testing
@testable import PestoCore

@Suite("Quick Insert, file protection, and keyboard search hardening")
struct QuickInsertAndInboxHardeningTests {
    @Test("SealedGroupFile and SharedInbox pin their platform file protection classes")
    func whenCheckingGroupFileProtection_thenClassesMatchADRs() {
        #if os(iOS)
        #expect(SealedGroupFile.writeOptions.contains(.completeFileProtectionUntilFirstUserAuthentication))
        #expect(!SealedGroupFile.writeOptions.contains(.completeFileProtection))
        #expect(SharedInbox.writeOptions.contains(.completeFileProtection))
        #else
        #expect(SealedGroupFile.writeOptions.contains(.atomic))
        #expect(SharedInbox.writeOptions.contains(.atomic))
        #endif
    }

    @Test("QuickInsertSelection stops decrypting recent clips once maxRecent is full and skips oversized clips")
    func whenRecentSectionIsFullOrClipOversized_thenSelectionSkipsReads() {
        let oversized = ClipboardItem(
            timestamp: .now,
            type: .text,
            previewText: "huge",
            contentHash: "huge-hash",
            byteSize: QuickInsertPolicy.maxEntryBytes + 1,
            deviceID: "dev",
            sequenceNumber: 1
        )
        let recent = [oversized] + (0..<(QuickInsertPolicy.maxRecent + 80)).map { index in
            ClipboardItem(
                timestamp: Date.now.addingTimeInterval(TimeInterval(-index - 1)),
                type: .text,
                previewText: "clip \(index)",
                contentHash: "hash-\(index)",
                byteSize: 16,
                deviceID: "dev",
                sequenceNumber: Int64(index + 2)
            )
        }

        var readIDs: [UUID] = []
        let reader = QuickInsertSelection.Reader(text: { item in
            readIDs.append(item.id)
            return "clip body \(item.sequenceNumber)"
        })

        let result = QuickInsertSelection.lists(pinned: [], recent: recent, collections: [], reader: reader)
        #expect(result.entries.count == QuickInsertPolicy.maxRecent)
        #expect(!readIDs.contains(oversized.id))
        #expect(readIDs.count == QuickInsertPolicy.maxRecent)
    }

    @Test("QuickInsertSelection CleanTextCache skips decryption for unchanged clips while enforcing eligibility")
    func whenRebuildingWithCleanTextCache_thenUnchangedClipsAvoidDecryptAndSensitiveIsDropped() {
        let item = ClipboardItem(
            timestamp: .now,
            type: .text,
            previewText: "hello",
            contentHash: "abc123",
            byteSize: 12,
            deviceID: "dev",
            sequenceNumber: 1
        )
        let cache = QuickInsertSelection.CleanTextCache()
        var reads = 0
        let reader = QuickInsertSelection.Reader(text: { _ in
            reads += 1
            return "hello world"
        })

        let first = QuickInsertSelection.lists(
            pinned: [], recent: [item], collections: [], reader: reader, cleanTextCache: cache
        )
        #expect(first.entries.count == 1)
        #expect(reads == 1)

        // Second build with unchanged item must not call reader.text again.
        let second = QuickInsertSelection.lists(
            pinned: [], recent: [item], collections: [], reader: reader, cleanTextCache: cache
        )
        #expect(second.entries.count == 1)
        #expect(reads == 1)

        // Marking the clip sensitive must exclude it immediately even though it is cached.
        item.sensitivityRaw = SensitivityCategory.apiKey.rawValue
        let third = QuickInsertSelection.lists(
            pinned: [], recent: [item], collections: [], reader: reader, cleanTextCache: cache
        )
        #expect(third.entries.isEmpty)
        #expect(reads == 1)
    }

    @Test("QuickInsertGIFStore revisioned sync skips unchanged GIFs without rewriting and prunes legacy files")
    func whenSyncingSameGIFRevisionTwice_thenFileIsNotRewritten() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("pesto-gif-rev-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let store = QuickInsertGIFStore(root: root)
        let key = SymmetricKey(size: .bits256)
        let id = UUID()
        let gif = Data("GIF89a-test-payload".utf8)

        // Plant a legacy-named file that should be pruned by revisioned sync.
        let legacyURL = store.fileURL(for: id)
        let legacyBox = try AES.GCM.seal(
            gif, using: key, authenticating: Data("quick-insert-gif:\(id.uuidString)".utf8)
        )
        try FileManager.default.createDirectory(at: store.directory, withIntermediateDirectories: true)
        try #require(legacyBox.combined).write(to: legacyURL)
        #expect(try store.read(id: id, with: key) == gif)

        var makeCalls = 0
        let wanted = [QuickInsertGIFStore.Wanted(id: id, revision: "rev1") {
            makeCalls += 1
            return gif
        }]
        try store.sync(wanted: wanted, with: key)
        #expect(makeCalls == 1)
        #expect(!FileManager.default.fileExists(atPath: legacyURL.path))
        let revURL = try #require(store.fileURL(for: id, revision: "rev1"))
        let firstMTime = try #require(
            FileManager.default.attributesOfItem(atPath: revURL.path)[.modificationDate] as? Date
        )

        // Second sync with the same revision must not call make or rewrite the file.
        try store.sync(wanted: wanted, with: key)
        #expect(makeCalls == 1)
        let secondMTime = try #require(
            FileManager.default.attributesOfItem(atPath: revURL.path)[.modificationDate] as? Date
        )
        #expect(firstMTime == secondMTime)
        #expect(try store.read(id: id, revision: "rev1", with: key) == gif)
    }

    @Test("QuickInsertSet removing entryIDs and collectionID strips items immediately")
    func whenRemovingEntriesOrCollection_thenSetDropsThemImmediately() {
        let keepID = UUID()
        let dropID = UUID()
        let colID = UUID()
        let keep = QuickInsertEntry(
            id: keepID, section: .recent, kind: .text, title: "Keep", text: "Keep", expandsOnInsert: false
        )
        let drop = QuickInsertEntry(
            id: dropID, section: .collection, kind: .text, title: "Drop", text: "Drop", expandsOnInsert: false
        )
        let collection = QuickInsertCollection(
            id: colID, name: "Work", symbolName: "folder", color: "#34C759", entryIDs: [dropID]
        )
        let set = QuickInsertSet(createdAt: .now, entries: [keep, drop], collections: [collection])

        let afterEntryRemoval = set.removing(entryIDs: [dropID])
        #expect(afterEntryRemoval.entries.map(\.id) == [keepID])
        #expect(afterEntryRemoval.collections.isEmpty)

        let afterColRemoval = set.removing(collectionID: colID)
        #expect(afterColRemoval.entries.map(\.id) == [keepID])
        #expect(afterColRemoval.collections.isEmpty)
    }

    @Test("KeyboardMenu and QuickInsertMenu report locked once expiresAt passes")
    func whenLockExpiryPasses_thenMenusReportLocked() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let expiry = start.addingTimeInterval(60)
        let entry = QuickInsertEntry(
            id: UUID(), section: .recent, kind: .text, title: "Note", text: "Note", expandsOnInsert: false
        )
        let set = QuickInsertSet(createdAt: start, entries: [entry], expiresAt: expiry)

        let keyboardMenu = KeyboardMenu(hasFullAccess: true, now: start) { set }
        #expect(keyboardMenu.state == .ready)
        #expect(!keyboardMenu.isLockedAt(start.addingTimeInterval(59)))
        #expect(keyboardMenu.isLockedAt(expiry))

        let autoFillMenu = QuickInsertMenu(set: set, now: start)
        #expect(autoFillMenu.state == .ready)
        #expect(!autoFillMenu.isLockedAt(start.addingTimeInterval(59)))
        #expect(autoFillMenu.isLockedAt(expiry))
    }

    @Test("KeyboardMenu and QuickInsertMenu report locked when the clock is set back before set creation")
    func whenClockRollsBackBeforeSetCreation_thenMenusReportLocked() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let expiry = start.addingTimeInterval(60)
        let rolledBack = start.addingTimeInterval(-10)
        let entry = QuickInsertEntry(
            id: UUID(), section: .recent, kind: .text, title: "Note", text: "Note", expandsOnInsert: false
        )
        let set = QuickInsertSet(createdAt: start, entries: [entry], expiresAt: expiry)

        // Initialized after the clock was set back: immediately locked.
        let lockedKeyboard = KeyboardMenu(hasFullAccess: true, now: rolledBack) { set }
        #expect(lockedKeyboard.state == .locked)
        let lockedAutoFill = QuickInsertMenu(set: set, now: rolledBack)
        #expect(lockedAutoFill.state == .locked)

        // Initialized while unlocked, then checked after the clock moves backwards: locked.
        let keyboardMenu = KeyboardMenu(hasFullAccess: true, now: start) { set }
        #expect(keyboardMenu.state == .ready)
        #expect(keyboardMenu.isLockedAt(rolledBack))

        let autoFillMenu = QuickInsertMenu(set: set, now: start)
        #expect(autoFillMenu.state == .ready)
        #expect(autoFillMenu.isLockedAt(rolledBack))
    }

    @Test("KeyboardMenu fast byte search handles 1,200 large entries, Hebrew folding, and prefix priority")
    func whenSearchingLargeKeyboardSet_thenMatchesAreFastAndOrdered() {
        let filler = String(repeating: "lorem ipsum dolor sit amet ", count: 45)
        var entries: [QuickInsertEntry] = (0..<1198).map { index in
            QuickInsertEntry(
                id: UUID(), section: .recent, kind: .text, title: "Entry \(index)",
                text: "\(filler) token\(index)", expandsOnInsert: false
            )
        }
        let inside = QuickInsertEntry(
            id: UUID(), section: .recent, kind: .text, title: "Other note",
            text: "contains café and שָׁלוֹם inside", expandsOnInsert: false
        )
        let prefix = QuickInsertEntry(
            id: UUID(), section: .recent, kind: .text, title: "Cafe menu",
            text: "espresso", expandsOnInsert: false
        )
        entries.append(contentsOf: [inside, prefix])
        let set = QuickInsertSet(createdAt: .now, entries: entries)
        let menu = KeyboardMenu(hasFullAccess: true) { set }

        // Warm index once, then measure keystroke search speed.
        let cafeMatches = menu.entries(matching: "cafe")
        #expect(cafeMatches.map(\.id) == [prefix.id, inside.id])

        // Hebrew niqqud and final-form folding still match.
        let hebrewMatches = menu.entries(matching: "שלום")
        #expect(hebrewMatches.map(\.id) == [inside.id])

        var elapsedMs: [Double] = []
        for _ in 0..<7 {
            let t0 = ContinuousClock.now
            _ = menu.entries(matching: "token999")
            let dt = t0.duration(to: .now)
            elapsedMs.append(Double(dt.components.seconds) * 1000.0 + Double(dt.components.attoseconds) / 1e15)
        }
        elapsedMs.sort()
        let medianMs = elapsedMs[elapsedMs.count / 2]
        let isCI = ProcessInfo.processInfo.environment["CI"] != nil
        let limitMs: Double = isCI ? 40.0 : 12.0
        #expect(medianMs < limitMs, "Expected keyboard search median < \(limitMs) ms, got \(medianMs) ms")
    }
}
