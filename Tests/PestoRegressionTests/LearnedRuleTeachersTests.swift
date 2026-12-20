// SPDX-License-Identifier: MIT
import Foundation
import Testing

@Suite("Only a person's choice teaches a sensitivity rule (ADR 0003)")
struct LearnedRuleTeachersTests {
    /// Sync, a backup restore, Undo, AppleScript and Shortcuts change a clip's flags too; none of them may teach. The
    /// two files allowed are the choices a person makes on a card.
    /// `LearnedRuleStore` is the one place a person adds a site or an app by hand in Settings (ADR 0003); the menu
    /// command Always Cover Clips from an App reaches it through `ClipEditor`.
    private let teachers: Set<String> = [
        "Sources/Core/Storage/ClipEditor.swift",
        "Sources/Core/Storage/Models/StorageService+SecretChoices.swift",
        "Sources/Core/Storage/LearnedRuleStore.swift"
    ]

    @Test("a rule is taught only by Mark as Sensitive, Treat as Secret, Not a Secret, Always Cover and Add Rule")
    func onlyTheChoicesTeach() throws {
        let changePattern = try NSRegularExpression(pattern: #"\bLearnedSensitivityJudge\s*\.\s*change\s*\("#)
        var offenders: [String] = []
        for file in try SourceTree.everySwiftFile() {
            let path = SourceTree.relativePath(file)
            guard !teachers.contains(path),
                  path != "Sources/Core/Pasteboard/LearnedSensitivityJudge.swift" else { continue }
            let text = try String(contentsOf: file, encoding: .utf8)
            let range = NSRange(text.startIndex..., in: text)
            if changePattern.firstMatch(in: text, range: range) != nil
                || (text.contains("LearnedSensitivityJudge") && text.contains(".change("))
            {
                offenders.append(path)
            }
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

    /// The menu command (`ClipEditor`) and the Add Rule sheets on the Mac and iOS are the explicit commands.
    @Test("a cover-app rule is built only by the Judge, and reached only from the explicit commands")
    func coverAppIsTaughtOnlyByExplicitCommands() throws {
        let allowed: Set = [
            "Sources/Core/Storage/ClipEditor.swift",
            "Sources/Core/Storage/LearnedRuleStore.swift",
            "Sources/Core/Pasteboard/LearnedSensitivityJudge.swift",
            "Sources/Features/Settings/LearnedRuleAddSheet.swift",
            "Sources/Mobile/LearnedRuleAddSheet.swift"
        ]
        var offenders: [String] = []
        for file in try SourceTree.everySwiftFile() {
            let path = SourceTree.relativePath(file)
            guard !allowed.contains(path) else { continue }
            let text = try String(contentsOf: file, encoding: .utf8)
            if text.contains("coveringAppWithBundleID") || text.contains(".coverApp(bundleID:") {
                offenders.append(path)
            }
        }
        #expect(offenders.isEmpty, "an app is never inferred: \(offenders.joined(separator: ", "))")
    }

    @Test("the ingest path reads the app rule only to flag a copy, never to refuse one")
    func ingestNeverDropsForAnAppRule() throws {
        let files = try SourceTree.everySwiftFile()
        let analysis = try #require(files.first { $0.lastPathComponent == "StorageService+Analysis.swift" })
        let text = try String(contentsOf: analysis, encoding: .utf8)
        let range = try #require(text.range(of: "func coverIfAppRuleApplies("))
        let signature = text[range.lowerBound...].prefix { $0 != "{" }
        #expect(!signature.contains("throws") && !signature.contains("->"), "a cover-app rule flags, it never refuses")
        let ingest = try #require(files.first { $0.lastPathComponent == "StorageService.swift" })
        let call = try String(contentsOf: ingest, encoding: .utf8)
            .split(separator: "\n").first { $0.contains("coverIfAppRuleApplies(") }
        #expect(call?.contains("return") == false && call?.contains("try") == false)
    }
}
