// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore

@Suite("Settings guide covers indexed settings")
struct SettingsGuideCoverageTests {
    @Test("every indexed Settings pane is documented in docs/guide/settings.md")
    func whenSettingsPanesAreIndexed_thenGuideDocumentsEveryPane() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let guideURL = root.appendingPathComponent("docs/guide/settings.md")
        let guide = try String(contentsOf: guideURL, encoding: .utf8).lowercased()

        let panes = Set(SettingsIndex.entries.map(\.pane))
        let missingPanes = panes.filter { !guide.contains($0.lowercased()) }.sorted()
        #expect(
            missingPanes.isEmpty,
            "Missing panes from docs/guide/settings.md: \(missingPanes.joined(separator: ", "))"
        )
    }

    @Test("every indexed setting has its title, anchor, or keyword in docs/guide/ or feature-reference.md")
    func whenSettingsAreIndexed_thenDocsCoverThem() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let guideDir = root.appendingPathComponent("docs/guide")
        let guideFiles = try FileManager.default.contentsOfDirectory(at: guideDir, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "md" }
        let featureRef = root.appendingPathComponent("docs/feature-reference.md")
        let corpus = try (guideFiles + [featureRef])
            .map { try String(contentsOf: $0, encoding: .utf8).lowercased() }
            .joined(separator: "\n")

        let missing = SettingsIndex.entries.filter { entry in
            let candidates = [entry.title, entry.anchor] + entry.keywords
            return !candidates.contains { !$0.isEmpty && corpus.contains($0.lowercased()) }
        }.map(\.title)

        #expect(missing.isEmpty, "Missing from docs/guide or feature-reference.md: \(missing.joined(separator: ", "))")
    }
}
