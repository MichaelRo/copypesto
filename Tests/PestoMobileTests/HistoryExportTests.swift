// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoMobile

@Suite("Exporting the history from Settings")
@MainActor
struct HistoryExportTests {
    private func writtenFile() throws -> URL {
        try ShareFile.write(Data("[]".utf8), fileName: "pesto-history", fileExtension: "json")
    }

    private func settle(_ export: HistoryExport) async {
        let deadline = ContinuousClock.now + .seconds(5)
        while export.isRunning, ContinuousClock.now < deadline {
            await Task.yield()
        }
    }

    @Test("the file is shared, and removed when the share sheet closes")
    func whenShared_thenTheFileGoesAfterwards() async throws {
        let file = try writtenFile()
        let export = HistoryExport()

        export.start { file }
        await settle(export)
        #expect(export.share?.files == [file])
        #expect(FileManager.default.fileExists(atPath: file.path))

        export.share = nil
        export.finish()
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }

    @Test("Settings closing while the export runs leaves no file and shares nothing")
    func whenCancelled_thenNoFileStays() async throws {
        let file = try writtenFile()
        let export = HistoryExport()
        let (gate, open) = AsyncStream.makeStream(of: Void.self)

        export.start {
            for await _ in gate {}
            return file
        }
        await Task.yield()
        export.cancel()
        open.finish()
        await settle(export)

        #expect(export.share == nil)
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }
}
