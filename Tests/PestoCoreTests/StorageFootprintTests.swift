// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore

@Suite("What Pesto takes on disk")
struct StorageFootprintTests {
    private func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("footprint-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: url.appendingPathComponent("nested"), withIntermediateDirectories: true
        )
        return url
    }

    @Test("it adds up every file in the folder, the nested and hidden ones too")
    func whenFilesAreNested_thenAllAreCounted() throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let empty = StorageFootprint.allocatedBytes(in: folder)
        try Data(count: 100_000).write(to: folder.appendingPathComponent("clips.store"))
        try Data(count: 200_000).write(to: folder.appendingPathComponent("nested/.external"))

        let used = StorageFootprint.allocatedBytes(in: folder) - empty

        #expect(used >= 300_000)
        #expect(used < 400_000)
    }

    @Test("a folder that is not there takes nothing")
    func whenMissing_thenZero() {
        let missing = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        #expect(StorageFootprint.allocatedBytes(in: missing) == 0)
    }

    @Test("a link is not followed out of the folder")
    func whenALinkLeavesTheFolder_thenItsTargetIsNotCounted() throws {
        let folder = try folder()
        let outside = try self.folder()
        defer {
            try? FileManager.default.removeItem(at: folder)
            try? FileManager.default.removeItem(at: outside)
        }
        try Data(count: 500_000).write(to: outside.appendingPathComponent("elsewhere"))
        try FileManager.default.createSymbolicLink(
            at: folder.appendingPathComponent("link"), withDestinationURL: outside
        )

        #expect(StorageFootprint.allocatedBytes(in: folder) < 100_000)
    }
}
