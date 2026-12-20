// SPDX-License-Identifier: MIT
import AppKit
import Foundation
import Testing
@testable import PestoCore

@Suite("PasteboardWatcher transient share-folder pictures")
struct PasteboardWatcherTransientPictureTests {
    @Test("a GIF file URL inside a transient share folder is captured as image bytes, not a fragile file path")
    func whenTransientShareFolderGIFFileURL_thenCapturedAsImageBytes() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("share-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let fileURL = dir.appendingPathComponent("Goodbye.gif")
        let gif = SeedFixtures.animatedGIFData(side: 16)
        try gif.write(to: fileURL)

        let board = FakePasteboard()
        let watcher = PasteboardWatcher(
            pasteboard: board, frontmostProvider: FakeFrontmost(bundleID: "com.google.Chrome")
        )
        let collector = CaptureCollector()
        await watcher.onCapture { collector.append($0) }
        board.writeFiles([fileURL])
        await watcher.tick()

        let capture = try #require(collector.first)
        #expect(capture.typeIdentifier == "com.compuserve.gif")
        #expect(capture.payload == gif)
    }

    @Test("a regular non-temporary GIF file URL stays a file clip")
    func whenRegularFinderGIFFileURL_thenStaysFileClip() async throws {
        let homeURL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Desktop/not-transient-test-\(UUID().uuidString).gif")
        let board = FakePasteboard()
        let watcher = PasteboardWatcher(
            pasteboard: board, frontmostProvider: FakeFrontmost(bundleID: "com.apple.finder")
        )
        let collector = CaptureCollector()
        await watcher.onCapture { collector.append($0) }
        board.writeFiles([homeURL])
        await watcher.tick()

        let capture = try #require(collector.first)
        #expect(capture.typeIdentifier == NSPasteboard.PasteboardType.fileURL.rawValue)
    }

    @Test("a symlink inside a temp folder is rejected by isTransientTempFile and RemoteFileClip.picture")
    func whenTempFolderContainsSymlink_thenRejected() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("share-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let targetFile = dir.appendingPathComponent("real.gif")
        try SeedFixtures.animatedGIFData(side: 16).write(to: targetFile)
        let symlinkURL = dir.appendingPathComponent("link.gif")
        try FileManager.default.createSymbolicLink(at: symlinkURL, withDestinationURL: targetFile)

        #expect(!RemoteFileClip.isTransientTempFile(symlinkURL))
        #expect(RemoteFileClip.picture(from: [symlinkURL]) == nil)
    }
}
