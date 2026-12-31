// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore

@Suite("The guide states what the code does")
struct GuideClaimsTests {
    private func guide(_ name: String) throws -> String {
        try String(contentsOf: SourceTree.repositoryRoot.appendingPathComponent(name), encoding: .utf8)
    }

    @Test("Paste As lists the transforms there are and counts them from the enum (V-A7)")
    func transformsAreTrue() throws {
        let text = try guide("docs/guide/using-pesto.md")
        #expect(
            text.contains("\(TextTransform.allCases.count) transforms"),
            "the count is not \(TextTransform.allCases.count)"
        )
        #expect(!text.contains("snake_case") && !text.contains("kebab-case"), "Pesto has no such conversion")
        for name in ["camelCase", "PascalCase", "Slug-Case"] {
            #expect(text.contains(name), "\(name) is a transform the guide does not list")
        }
    }

    @Test("the feature reference does not claim snippet files Pesto cannot read (V-A7)")
    func snippetImportClaimIsTrue() throws {
        let text = try guide("docs/feature-reference.md")
        #expect(!text.contains("snippets files from Raycast, TextExpander or Alfred"))
    }

    @Test("⌥⌘V is only ever named as history: paste the previous clip starts unset (ADR 0012)")
    func pastePreviousIsNotADefault() throws {
        #expect(GlobalShortcut.pastePrevious.defaultBinding == nil, "the default came back; update the guides")
        // ⌃⌥⌘V (plain text) contains ⌥⌘V, so a control key in front rules the match out.
        let namesIt = try NSRegularExpression(pattern: "(?<!⌃)⌥⌘V")
        let history = ["was ", "before", "no longer", "keep it", "keeps it"]
        let root = SourceTree.repositoryRoot
        var files = try SourceTree.files(in: "docs/guide", extensions: ["md"], minimum: 5, under: root)
        files += try SourceTree.files(in: "Sources/Features", minimum: 100, under: root)
        files += ["README.md", "docs/feature-reference.md", "CONTRIBUTING.md"].map { root.appendingPathComponent($0) }
        var offenders: [String] = []
        for file in files {
            for (number, line) in try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n")
                .enumerated()
                where namesIt.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) != nil
                && !history.contains(where: line.contains)
            {
                offenders.append("\(SourceTree.relativePath(file)):\(number + 1)")
            }
        }

        #expect(offenders.isEmpty, "name ⌥⌘V only as what it used to be: \(offenders.joined(separator: ", "))")
    }

    @Test("the numbers the docs give for Undo and the History Lock window are the code's")
    func limitsInProseAreTheCodes() throws {
        let megabyte = 1024 * 1024
        let reference = try guide("docs/feature-reference.md")
        #expect(reference.contains("The last \(UndoPolicy.maxEntries) actions"), "the Undo entry count changed")
        #expect(reference.contains("at most \(UndoPolicy.maxHeldBytes / megabyte) MB"), "the Undo size limit changed")
        #expect(
            reference.contains("clips over \(UndoPolicy.maxClipBytes / megabyte) MB"),
            "the Undo clip limit changed"
        )
        let privacy = try guide("docs/guide/privacy-and-security.md")
        #expect(privacy.contains("clips over \(UndoPolicy.maxClipBytes / megabyte) MB are never kept"))
        let settings = try guide("docs/guide/settings.md")
        #expect(AuthenticationGrace.choices == [1, 5, 15, 60], "the grace choices changed; update the guides")
        #expect(settings.contains("(1, 5, 15 minutes or 1 hour)"))
        #expect(privacy.contains("1, 5, 15 or 60 minutes"))
    }

    @Test("the import, backup, size and allowance numbers in the guide are the code's")
    func importBackupAndAllowanceNumbersAreTheCodes() throws {
        let megabyte = 1024 * 1024
        let moving = try guide("docs/guide/moving-from.md")
        #expect(ImportCap.perImport.maxClips == 20_000 && ClipboardAppLibraryReader.maxRecords == 20_000)
        #expect(ImportCap.perImport.maxBytes == 1_000_000_000)
        #expect(ClipboardAppLibraryReader.maxPayloadBytes == 500_000_000)
        #expect(
            moving
                .contains(
                    "at most 20,000 clips at a time, up to 1 GB of them from Paste and 500 MB from any other app"
                ),
            "an import limit changed; update the guide"
        )
        #expect(UndoPolicy.maxClipsPerEntry == 200)
        #expect(moving.contains("An import of up to 200 clips is one"), "the Undo clip limit changed; update the guide")

        let settings = try guide("docs/guide/settings.md")
        #expect(AutoBackupSettings.largestClipBytes == 10 * megabyte)
        #expect(settings.contains("clips over 10 MB"), "the backup clip limit changed; update the guide")

        let allowances = ExclusionAllowances.Length.allCases.map(\.rawValue).sorted()
        #expect(allowances == [0, 15, 60, 240], "the allowance lengths changed; update the guides")
        #expect(settings.contains("15 minutes, 1 hour, 4 hours or until Pesto quits"))
        let privacy = try guide("docs/guide/privacy-and-security.md")
        #expect(privacy.contains("15 minutes, an hour, four hours or until Pesto quits"))
        #expect(privacy.contains("any clip over 10 MB, are never sent"), "sync skips clips over the backup's 10 MB")
    }

    @Test(
        "retention defaults in the guide match OnboardingDefaults, Setting.retentionDays and Setting.retentionMaxItems"
    )
    func retentionDefaultsInGuideMatchCode() throws {
        #expect(OnboardingDefaults.newInstallRetentionDays == 90)
        #expect(Setting.retentionDays.defaultValue == 30)
        #expect(Setting.retentionMaxItems.defaultValue == 5000)

        for path in ["docs/guide/moving-from.md", "docs/guide/faq.md", "docs/guide/settings.md"] {
            let text = try guide(path)
            #expect(text.contains("90 days"), "\(path) must name the 90-day new-install retention default")
        }
        let faq = try guide("docs/guide/faq.md")
        #expect(faq.contains("5,000"))
        #expect(faq.contains("group.net.copypesto.pesto"))
        #expect(faq.contains("net.copypesto.pesto.syncDeviceKeys"))
        #expect(faq.contains("net.copypesto.pesto.syncKey.*"))
        let settings = try guide("docs/guide/settings.md")
        #expect(settings.contains("5,000"))
        #expect(!settings.contains("30 days on iPhone and iPad"), "iPhone and iPad onboarding sets 90-day retention")
        #expect(settings.contains("Restart Now"), "GeneralSettings button is Restart Now")
        #expect(settings.contains("Encrypted on this Mac"), "PrivacySettings header is Encrypted on this Mac")
        #expect(settings.contains("Clear history when the screen locks"), "GeneralSettings toggle label")
    }

    @Test("Dec 30 literal-editor guide claims stay pinned to code (D8, D13, D14, D23)")
    func literalEditorClaimsMatchCode() throws {
        let iosGuide = try guide("docs/guide/iphone-and-ipad.md")
        #expect(iosGuide.contains("**Privacy → Set Expiry**"), "iOS Set Expiry lives inside the Privacy submenu")
        #expect(iosGuide.contains("Strip photo metadata when dragging out"))

        let privacy = try guide("docs/guide/privacy-and-security.md")
        #expect(!privacy.contains("offer *Decode JWT* under *Show*"), "Decode JWT is a top-level Open action")
        #expect(privacy.contains("4 MB per clip"))

        let moving = try guide("docs/guide/moving-from.md")
        for token in ["{date}", "{time}", "{datetime}", "{cursor}", "{clipboard}", "{selection}", "{uuid}"] {
            #expect(moving.contains(token), "moving-from.md must list converted Raycast placeholder \(token)")
        }
    }
}
