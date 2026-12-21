// SPDX-License-Identifier: MIT
import Foundation
import Testing

@Suite("Concurrency isolation escapes carry a safety rationale")
struct IsolationEscapeScanTests {
    private static let escapeTokens = ["@unchecked Sendable", "nonisolated(unsafe)"]

    @Test("every @unchecked Sendable and nonisolated(unsafe) in Sources has an adjacent safety comment")
    func whenScanningSourcesForIsolationEscapes_thenEachHasSafetyComment() throws {
        var undocumented: [String] = []
        for file in try SourceTree.everySwiftFile() {
            let lines = try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n")
            for (index, line) in lines.enumerated() {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.hasPrefix("//") { continue }
                guard Self.escapeTokens.contains(where: { line.contains($0) }) else { continue }
                if !hasAdjacentComment(lines: lines, at: index) {
                    undocumented.append("\(SourceTree.relativePath(file)):\(index + 1)")
                }
            }
        }
        #expect(
            undocumented.isEmpty,
            "Document the thread-safety invariant directly above each escape: \(undocumented.joined(separator: ", "))"
        )
    }

    @Test("KeyNavCoordinator is @MainActor with no nonisolated(unsafe) escapes")
    func whenInspectingKeyNavCoordinator_thenMainActorAndNoUnsafeEscapes() throws {
        let file = SourceTree.sources.appendingPathComponent("Features/Grid/KeyNavCoordinator.swift")
        let text = try String(contentsOf: file, encoding: .utf8)
        #expect(text.contains("@MainActor\nfinal class KeyNavCoordinator"))
        #expect(!text.contains("nonisolated(unsafe)"))
    }

    private func hasAdjacentComment(lines: [String], at index: Int) -> Bool {
        if lines[index].contains("//") { return true }
        var cursor = index - 1
        var sawAttribute = 0
        while cursor >= 0, sawAttribute < 4 {
            let prev = lines[cursor].trimmingCharacters(in: .whitespaces)
            if prev.hasPrefix("//") { return true }
            if prev.hasPrefix("@") {
                sawAttribute += 1
                cursor -= 1
                continue
            }
            break
        }
        return false
    }
}
