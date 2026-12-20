// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation
import SwiftData
import Testing
@testable import PestoCore

@Suite("Long snippet (>500 chars) expansion and backup round-trip", .serialized)
struct LongSnippetBackupTests {
    private let base = Date(timeIntervalSince1970: 1_800_000_000)

    @Test("a snippet over 500 chars expands completely and survives encrypted backup and restore intact")
    func whenLongFillInSnippetBackedUpAndRestored_thenFullBodyAndExpansionSurvive() async throws {
        let source = try ModelContainerSetup.makeInMemory()
        let target = try ModelContainerSetup.makeInMemory()
        let sourceService = StorageService(modelContainer: source)
        let targetService = StorageService(modelContainer: target)

        let paragraphs = (1...12).map { index in
            "Section \(index): Basil, pine nuts, olive oil, aged parmesan, and sea salt ground gently in a mortar."
        }.joined(separator: "\n")
        let longBody = "Hello {{input:Recipient}} on {{isodate}},\n\n\(paragraphs)\n\nWarmly,\nPesto"
        #expect(longBody.count > 900)

        let payload = Data(longBody.utf8)
        try await sourceService.ingest(PasteboardCapture(
            typeIdentifier: "public.utf8-plain-text",
            payload: payload,
            payloadString: longBody,
            frontmostBundleID: "com.apple.Notes",
            timestamp: base,
            contentHash: SHA256.hash(data: payload).map { String(format: "%02x", $0) }.joined()
        ))

        let sourceContext = ModelContext(source)
        let clip = try #require(try sourceContext.fetch(FetchDescriptor<ClipboardItem>()).first)
        clip.customTitle = "Long Recipe Reply"
        clip.isPinned = true
        try sourceContext.save()
        #expect(clip.isTemplate)

        let export = try await sourceService.backupRecords(includeSensitive: false)
        let key = BackupKey.generate()
        let archive = try BackupFile.write(
            records: export.records,
            origin: BackupOrigin(sequence: 1, deviceID: "mac-a", createdAt: base),
            key: key,
            passphrase: "correct horse battery staple",
            iterations: 1000
        )
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("pesto-long-snippet-\(UUID().uuidString).pestobackup")
        try archive.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }

        let verified = try BackupFile.verify(url: url, credential: .passphrase("correct horse battery staple"))
        _ = try await targetService.restore(verified)

        let restoredContext = ModelContext(target)
        let restored = try #require(try restoredContext.fetch(FetchDescriptor<ClipboardItem>()).first)
        #expect(restored.isTemplate)
        #expect(restored.customTitle == "Long Recipe Reply")
        #expect(restored.isPinned)

        let restoredText = try #require(ClipText.full(of: restored))
        #expect(restoredText == longBody)
        #expect(restoredText.count > 900)

        let expanded = try #require(TemplateExpander.expansionWithCaret(
            of: restoredText,
            isSnippet: restored.isTemplate,
            at: base,
            fills: SnippetFills(values: ["Recipient": "Alex"])
        ))
        #expect(expanded.text.contains("Hello Alex on 2027-01-15,"))
        #expect(expanded.text.contains("Section 12:"))
        #expect(!expanded.text.contains("{{"))
    }
}
