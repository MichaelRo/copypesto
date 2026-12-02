// SPDX-License-Identifier: MIT
import Foundation
import Testing

@Suite("Only a person's choice teaches a sensitivity rule (ADR 0090)")
struct LearnedRuleTeachersTests {
    /// Sync, a backup restore, Undo, AppleScript and Shortcuts change a clip's flags too; none of them may teach. The
    /// two files allowed are the choices a person makes on a card.
    private let teachers: Set<String> = ["ClipEditor.swift", "StorageService+SecretChoices.swift"]

    @Test("a rule is taught only by Mark as Sensitive, Treat as Secret and Not a Secret")
    func onlyTheChoicesTeach() throws {
        var offenders: [String] = []
        for file in try SourceTree.everySwiftFile() where !teachers.contains(file.lastPathComponent)
            && file.lastPathComponent != "LearnedSensitivityJudge.swift"
        {
            let text = try String(contentsOf: file, encoding: .utf8)
            if text.contains("LearnedSensitivityJudge.change(") { offenders.append(file.lastPathComponent) }
        }
        #expect(offenders.isEmpty, "only a person's choice teaches: \(offenders.joined(separator: ", "))")
    }

    @Test("Strict admission never reads the learned rules: a rule cannot make a copy vanish")
    func strictAdmissionIgnoresRules() throws {
        let strict = try SourceTree.everySwiftFile()
            .filter { $0.lastPathComponent == "StorageService+StrictMedia.swift" }
        #expect(strict.count == 1)
        for file in strict {
            let text = try String(contentsOf: file, encoding: .utf8)
            #expect(!text.contains("learnedRules") && !text.contains("LearnedSensitivityJudge"))
        }
    }
}
