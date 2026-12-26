// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation
import Testing
@testable import PestoCore

@Suite("QuickInsertPictureStore")
struct QuickInsertPictureStoreTests {
    private func withStore(_ body: (QuickInsertPictureStore, URL, SymmetricKey) throws -> Void) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try body(QuickInsertPictureStore(root: root), root, SymmetricKey(size: .bits256))
    }

    private func entry(
        _ id: UUID = UUID(), section: QuickInsertEntry.Section = .recent, age: TimeInterval = 0,
        isAnimated: Bool = false, kind: ClipboardType = .image
    )
    -> QuickInsertEntry {
        QuickInsertEntry(
            id: id, section: section, kind: kind, title: "", text: "", expandsOnInsert: false,
            date: Date(timeIntervalSince1970: 1_000_000 - age), isAnimated: isAnimated, thumbnailRevision: "1-aa"
        )
    }

    @Test("a picture opens with the set's key for its own entry, and leaves with its clip and with the set")
    func whenSynced_thenThePictureOpensUntilItsClipLeaves() throws {
        try withStore { store, _, key in
            let (kept, removed) = (entry(), entry())
            let bytes = Data(repeating: 9, count: 5000)
            let wanted = [kept, removed].map { QuickInsertPictureStore.Wanted(id: $0.id, revision: "1-aa") { bytes } }
            try store.sync(wanted: wanted, with: key)
            #expect(store.picture(for: kept, key: key) == bytes)
            #expect(store.picture(for: kept, key: SymmetricKey(size: .bits256)) == nil)
            #expect(store.picture(for: kept, key: nil) == nil)
            let url = try #require(store.fileURL(for: kept.id, revision: "1-aa"))
            #expect(try Data(contentsOf: url).range(of: bytes) == nil)

            store.remove(id: removed.id)
            #expect(store.picture(for: removed, key: key) == nil)
            #expect(store.picture(for: kept, key: key) == bytes)

            store.removeAll()
            #expect(!FileManager.default.fileExists(atPath: store.directory.path))
        }
    }

    @Test("a sidecar of another kind, or of another clip, does not open as a picture")
    func whenAFileIsMoved_thenItDoesNotOpen() throws {
        try withStore { store, root, key in
            let (first, second) = (entry(), entry())
            let thumbs = QuickInsertThumbStore(root: root)
            try thumbs.sync(wanted: [.init(id: first.id, revision: "1-aa") { Data([1, 2, 3]) }], with: key)
            try store.sync(wanted: [.init(id: second.id, revision: "1-aa") { Data([4, 5, 6]) }], with: key)
            let thumb = try #require(thumbs.fileURL(for: first.id, revision: "1-aa"))
            let picture = try #require(store.fileURL(for: second.id, revision: "1-aa"))
            let target = try #require(store.fileURL(for: first.id, revision: "1-aa"))

            try FileManager.default.copyItem(at: thumb, to: target)
            #expect(store.picture(for: first, key: key) == nil)
            try FileManager.default.removeItem(at: target)
            try FileManager.default.copyItem(at: picture, to: target)
            #expect(store.picture(for: first, key: key) == nil)
        }
    }

    @Test("the total has a limit: a picture there is no room for is left out, a smaller one after it is not")
    func whenTheTotalIsReached_thenSmallerPicturesStillFit() throws {
        try withStore { store, _, key in
            let big = QuickInsertPictureStore.maxPictureBytes
            #expect(QuickInsertPictureStore.maxTotalBytes == 8 * big)
            let sizes = Array(repeating: big, count: 7) + [big - 10, 11, 10, 1]
            let entries = sizes.map { _ in entry() }

            try store.sync(wanted: Self.wanted(entries, sizes), with: key)

            #expect(entries.map { store.picture(for: $0, key: key)?.count }
                == Array(repeating: big, count: 7) + [big - 10, nil, 10, nil])
        }
    }

    @Test("a picture with no room is made once, and again only when there is room")
    func whenThereIsNoRoom_thenThePictureIsNotMadeEachTime() throws {
        try withStore { store, _, key in
            let big = QuickInsertPictureStore.maxPictureBytes
            let sizes = Array(repeating: big, count: 9)
            let entries = sizes.map { _ in entry() }
            var made: [UUID] = []
            let wanted = Self.wanted(entries, sizes) { made.append($0) }

            try store.sync(wanted: wanted, with: key)
            #expect(made == entries.map(\.id))
            try store.sync(wanted: wanted, with: key)
            try store.sync(wanted: wanted, with: key)
            #expect(made.count == 9)

            try store.sync(wanted: Array(wanted.dropFirst()), with: key)
            #expect(made.count == 10)
            #expect(store.picture(for: entries[8], key: key)?.count == big)
            #expect(store.picture(for: entries[0], key: key) == nil)
            let files = try FileManager.default.contentsOfDirectory(atPath: store.directory.path)
            #expect(files.count == 8 && files.allSatisfy { $0.hasSuffix(".pestopicture") })
        }
    }

    @Test("what left the set is gone before the first new picture is made")
    func whenAClipLeaves_thenItsPictureGoesFirst() throws {
        try withStore { store, _, key in
            let (gone, new) = (entry(), entry())
            try store.sync(wanted: Self.wanted([gone], [5]), with: key)
            var seenWhileMaking: Data?? = .none

            try store.sync(wanted: Self.wanted([new], [6]) { _ in
                seenWhileMaking = .some(store.picture(for: gone, key: key))
            }, with: key)

            #expect(seenWhileMaking == .some(nil))
            #expect(store.picture(for: new, key: key)?.count == 6)
        }
    }

    @Test("pictures sealed under an older key are made again")
    func whenTheKeyIsNew_thenEveryPictureIsMadeAgain() throws {
        try withStore { store, _, key in
            let entries = [entry(), entry()]
            try store.sync(wanted: Self.wanted(entries, [5, 6]), with: SymmetricKey(size: .bits256))

            try store.sync(wanted: Self.wanted(entries, [5, 6]), with: key)

            #expect(entries.map { store.picture(for: $0, key: key)?.count } == [5, 6])
        }
    }

    private static func wanted(
        _ entries: [QuickInsertEntry], _ sizes: [Int], onMake: @escaping (UUID) -> Void = { _ in }
    )
        -> [QuickInsertPictureStore.Wanted]
    {
        zip(entries, sizes).map { entry, size in
            .init(id: entry.id, revision: "1-aa") {
                onMake(entry.id)
                return Data(repeating: 1, count: size)
            }
        }
    }

    @Test("a write cancelled while it makes its last picture removes nothing and adds nothing")
    func whenCancelledWhileMaking_thenTheFilesStay() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = QuickInsertPictureStore(root: root)
        let key = SymmetricKey(size: .bits256)
        let (first, last) = (UUID(), UUID())
        let one = QuickInsertPictureStore.Wanted(id: first, revision: "1-aa") { Data([1]) }
        try store.sync(wanted: [one], with: key)

        let task = Task {
            try store.sync(wanted: [one, .init(id: last, revision: "1-aa") {
                withUnsafeCurrentTask { $0?.cancel() }
                return Data([2])
            }], with: key)
        }
        try await task.value

        #expect(try store.read(id: first, revision: "1-aa", with: key) == Data([1]))
        #expect(try store.read(id: last, revision: "1-aa", with: key) == nil)
    }

    @Test("a cancelled write stops before the next picture and leaves the files it found")
    func whenCancelled_thenItStops() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = QuickInsertPictureStore(root: root)
        let key = SymmetricKey(size: .bits256)
        let (before, after) = (UUID(), UUID())
        try store.sync(wanted: [.init(id: before, revision: "1-aa") { Data([1]) }], with: key)

        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            try store.sync(wanted: [.init(id: after, revision: "1-aa") { Data([2]) }], with: key)
        }
        try await task.value

        #expect(try store.read(id: before, revision: "1-aa", with: key) == Data([1]))
        #expect(try store.read(id: after, revision: "1-aa", with: key) == nil)
    }

    @Test("up to twelve pinned pictures come first, then the newest, never a GIF or a text")
    func whenThereAreMany_thenPinnedAndNewestAreKept() {
        let pinned = (0..<14).map { entry(section: .pinned, age: Double(10_000 + $0)) }
        let recent = (0..<30).map { entry(age: Double($0)) }
        let others = [entry(isAnimated: true), entry(kind: .text)]
        let set = QuickInsertSet(createdAt: .now, entries: pinned + recent.reversed() + others)

        let listed = QuickInsertPictureStore.listed(in: set).map(\.id)

        #expect(listed == (pinned.prefix(12) + recent.prefix(12)).map(\.id))
    }
}
