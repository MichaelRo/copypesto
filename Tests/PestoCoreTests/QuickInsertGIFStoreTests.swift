// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation
import Testing
@testable import PestoCore

@Suite("QuickInsertGIFStore")
struct QuickInsertGIFStoreTests {
    private func makeRoot() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    private func wanted(_ blobs: [(id: UUID, data: Data)]) -> [QuickInsertGIFStore.Wanted] {
        blobs.map { blob in QuickInsertGIFStore.Wanted(id: blob.id, revision: "rev1") { blob.data } }
    }

    @Test("sync seals and opens GIFs, prunes removed IDs, and removeAll wipes the directory")
    func whenSyncedAndRemoved_thenGIFsLifecycleIsEnforced() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = QuickInsertGIFStore(root: root)
        let key = SymmetricKey(size: .bits256)
        let id1 = UUID()
        let id2 = UUID()
        let gif1 = Data("GIF89a-one".utf8)
        let gif2 = Data("GIF89a-two".utf8)

        try store.sync(wanted: wanted([(id1, gif1), (id2, gif2)]), with: key)
        #expect(try store.read(id: id1, revision: "rev1", with: key) == gif1)
        #expect(try store.read(id: id2, revision: "rev1", with: key) == gif2)

        try store.sync(wanted: wanted([(id2, gif2)]), with: key)
        #expect(try store.read(id: id1, revision: "rev1", with: key) == nil)
        #expect(try store.read(id: id2, revision: "rev1", with: key) == gif2)

        store.removeAll()
        #expect(try store.read(id: id2, revision: "rev1", with: key) == nil)
        #expect(!FileManager.default.fileExists(atPath: store.directory.path))
    }

    @Test("sync enforces maxGIFCount and maxGIFBytes caps")
    func whenCountOrSizeExceedsCap_thenExcessIsDropped() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = QuickInsertGIFStore(root: root)
        let key = SymmetricKey(size: .bits256)

        let oversized = Data(repeating: 0x47, count: QuickInsertGIFStore.maxGIFBytes + 1)
        let small = Data("GIF89a-ok".utf8)
        var blobs: [(id: UUID, data: Data)] = [(UUID(), oversized)]
        let validIDs = (0..<(QuickInsertGIFStore.maxGIFCount + 2)).map { _ in UUID() }
        for id in validIDs {
            blobs.append((id, small))
        }

        try store.sync(wanted: wanted(blobs), with: key)
        #expect(try store.read(id: blobs[0].id, revision: "rev1", with: key) == nil)
        for index in 0..<QuickInsertGIFStore.maxGIFCount {
            #expect(try store.read(id: validIDs[index], revision: "rev1", with: key) == small)
        }
        #expect(try store.read(id: validIDs[QuickInsertGIFStore.maxGIFCount], revision: "rev1", with: key) == nil)
    }
}
