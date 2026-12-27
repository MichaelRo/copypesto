// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation
import SwiftData
import Testing
@testable import PestoCore

@Suite("QuickInsertThumbStore")
struct QuickInsertThumbStoreTests {
    private func makeRoot() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    private final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var count = 0

        var value: Int {
            lock.withLock { count }
        }

        func bump() {
            lock.withLock { count += 1 }
        }
    }

    private func wanted(_ id: UUID, _ revision: String, bytes: Int = 100, counter: Counter? = nil)
        -> QuickInsertThumbStore.Wanted
    {
        QuickInsertThumbStore.Wanted(id: id, revision: revision) {
            counter?.bump()
            return Data(repeating: 7, count: bytes)
        }
    }

    @Test("an unchanged resync neither makes nor rewrites a thumbnail")
    func whenResyncedUnchanged_thenNothingIsMadeOrWritten() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = QuickInsertThumbStore(root: root)
        let key = SymmetricKey(size: .bits256)
        let id = UUID()
        let counter = Counter()
        try store.sync(wanted: [wanted(id, "1-aa", counter: counter)], with: key)
        let url = try #require(store.fileURL(for: id, revision: "1-aa"))
        let before = try Data(contentsOf: url)

        try store.sync(wanted: [wanted(id, "1-aa", counter: counter)], with: key)

        #expect(counter.value == 1)
        #expect(try Data(contentsOf: url) == before)
        #expect(try store.read(id: id, revision: "1-aa", with: key)?.count == 100)
    }

    @Test("a changed revision writes the new file and removes the old one")
    func whenTheRevisionChanges_thenItIsRewritten() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = QuickInsertThumbStore(root: root)
        let key = SymmetricKey(size: .bits256)
        let id = UUID()
        try store.sync(wanted: [wanted(id, "1-aa", bytes: 10)], with: key)
        try store.sync(wanted: [wanted(id, "1-bb", bytes: 20)], with: key)

        #expect(try store.read(id: id, revision: "1-bb", with: key)?.count == 20)
        #expect(try store.read(id: id, revision: "1-aa", with: key) == nil)
    }

    @Test("a clip that leaves the set loses its file, and an empty set removes the directory")
    func whenAClipLeaves_thenItsFileIsPruned() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = QuickInsertThumbStore(root: root)
        let key = SymmetricKey(size: .bits256)
        let first = UUID()
        let second = UUID()
        try store.sync(wanted: [wanted(first, "1-aa"), wanted(second, "1-aa")], with: key)
        try store.sync(wanted: [wanted(second, "1-aa")], with: key)

        #expect(try store.read(id: first, revision: "1-aa", with: key) == nil)
        #expect(try store.read(id: second, revision: "1-aa", with: key) != nil)

        try store.sync(wanted: [], with: key)
        #expect(!FileManager.default.fileExists(atPath: store.directory.path))
    }

    @Test("a file moved to another clip's name does not open, and is made again")
    func whenAFileIsMoved_thenItFailsToOpen() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = QuickInsertThumbStore(root: root)
        let key = SymmetricKey(size: .bits256)
        let source = UUID()
        let target = UUID()
        try store.sync(wanted: [wanted(source, "1-aa")], with: key)
        let from = try #require(store.fileURL(for: source, revision: "1-aa"))
        let to = try #require(store.fileURL(for: target, revision: "1-aa"))
        try FileManager.default.copyItem(at: from, to: to)

        #expect(throws: (any Error).self) { try store.read(id: target, revision: "1-aa", with: key) }
        let counter = Counter()
        try store.sync(wanted: [wanted(target, "1-aa", counter: counter)], with: key)
        #expect(counter.value == 1)
        #expect(try store.read(id: target, revision: "1-aa", with: key) != nil)
    }

    @Test("a file sealed under another key does not open")
    func whenTheKeyDiffers_thenItFailsToOpen() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = QuickInsertThumbStore(root: root)
        let id = UUID()
        try store.sync(wanted: [wanted(id, "1-aa")], with: SymmetricKey(size: .bits256))

        #expect(throws: (any Error).self) {
            try store.read(id: id, revision: "1-aa", with: SymmetricKey(size: .bits256))
        }
    }

    @Test("a thumbnail over 24 KB is not written and the total stays within 4 MB")
    func whenOverTheBounds_thenTheExcessIsLeftOut() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = QuickInsertThumbStore(root: root)
        let key = SymmetricKey(size: .bits256)
        let tooBig = UUID()
        let ids = (0..<200).map { _ in UUID() }
        var all = [wanted(tooBig, "1-aa", bytes: QuickInsertPolicy.maxThumbnailBytes + 1)]
        all += ids.map { wanted($0, "1-aa", bytes: QuickInsertPolicy.maxThumbnailBytes) }
        try store.sync(wanted: all, with: key)

        #expect(try store.read(id: tooBig, revision: "1-aa", with: key) == nil)
        let files = try FileManager.default.contentsOfDirectory(
            at: store.directory,
            includingPropertiesForKeys: [.fileSizeKey]
        ).filter { $0.pathExtension == "pestothumb" }
        let total = try files.reduce(0) { try $0 + #require($1.resourceValues(forKeys: [.fileSizeKey]).fileSize) }
        #expect(total <= QuickInsertThumbStore.maxTotalBytes)
        #expect(files.count == QuickInsertThumbStore.maxTotalBytes / (QuickInsertPolicy.maxThumbnailBytes + 28))
        #expect(try store.read(id: ids[0], revision: "1-aa", with: key) != nil)
    }

    @Test("a revision that is not a plain token never names a file")
    func whenTheRevisionIsNotSafe_thenNoFileIsMade() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = QuickInsertThumbStore(root: root)

        #expect(store.fileURL(for: UUID(), revision: "../x") == nil)
        #expect(store.fileURL(for: UUID(), revision: "") == nil)
    }

    @Test("a card draws its sidecar, else the thumbnail a set from before ADR 0022 carried inline")
    func whenAnEntryHasNoSidecar_thenTheInlineThumbnailIsUsed() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = QuickInsertThumbStore(root: root)
        let secrets = InMemorySecretStore()
        let keys = QuickInsertKeyStore(secrets: secrets)
        let key = try keys.loadOrCreate()
        let id = UUID()
        try store.sync(wanted: [wanted(id, "1-aa", bytes: 5)], with: key)
        let sidecar = QuickInsertEntry(
            id: id, section: .recent, kind: .image, title: "p", text: "", expandsOnInsert: false,
            thumbnail: Data([1]), thumbnailRevision: "1-aa"
        )
        let inline = QuickInsertEntry(
            id: UUID(), section: .recent, kind: .image, title: "p", text: "", expandsOnInsert: false,
            thumbnail: Data([9, 9])
        )
        let missing = QuickInsertEntry(
            id: UUID(), section: .recent, kind: .image, title: "p", text: "", expandsOnInsert: false,
            thumbnailRevision: "1-zz"
        )

        #expect(store.thumbnail(for: sidecar, keys: keys)?.count == 5)
        #expect(store.thumbnail(for: inline, keys: keys) == Data([9, 9]))
        #expect(store.thumbnail(for: missing, keys: keys) == nil)
        #expect(store.thumbnail(for: sidecar, key: key)?.count == 5, "the key the set opened with reads it too")
        #expect(store.thumbnail(for: sidecar, key: nil) == Data([1]), "no key falls back to what the entry carries")
        #expect(store.thumbnail(for: sidecar, key: SymmetricKey(size: .bits256)) == Data([1]))
    }

    @Test("a set written before sidecars, with an inline thumbnail, still opens")
    func whenAnOldSetIsOpened_thenItsInlineThumbnailDecodes() throws {
        let id = UUID()
        let thumb = Data([1, 2, 3]).base64EncodedString()
        let json = """
        {"createdAt":0,"entries":[{"id":"\(id.uuidString)","section":"recent","kind":"image","title":"p","text":"",\
        "expandsOnInsert":false,"thumbnail":"\(thumb)","recognizedText":"hello"}]}
        """
        let key = SymmetricKey(size: .bits256)
        let sealed = try SealedFileEnvelope.seal(
            JSONDecoder().decode(QuickInsertSet.self, from: Data(json.utf8)), as: .quickInsert, with: key
        )
        let set = try QuickInsertEnvelope.open(sealed, with: key)

        #expect(set.entries.first?.thumbnail == Data([1, 2, 3]))
        #expect(set.entries.first?.thumbnailRevision == nil)
        #expect(set.entries.first?.recognizedText == "hello")
    }
}
