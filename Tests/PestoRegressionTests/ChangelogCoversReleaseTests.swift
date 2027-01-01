// SPDX-License-Identifier: MIT
import Foundation
import Testing

/// The changelog stopped at 1.0.0 while four releases shipped. A version in `Pesto.yml` with no heading in
/// `CHANGELOG.md` fails here, so bumping the version is the reminder to write the entry.
@Suite("Changelog covers the release")
struct ChangelogCoversReleaseTests {
    @Test("every marketing version in Pesto.yml has a dated heading in CHANGELOG.md")
    func whenVersionIsSet_thenChangelogHasItsHeading() throws {
        let root = SourceTree.repositoryRoot
        let project = try String(contentsOf: root.appendingPathComponent("Pesto.yml"), encoding: .utf8)
        let changelog = try String(contentsOf: root.appendingPathComponent("CHANGELOG.md"), encoding: .utf8)
        let versions = Set(project.matches(of: /MARKETING_VERSION:\s*"([^"]+)"/).map { String($0.output.1) })
        #expect(!versions.isEmpty)
        for version in versions {
            let heading = "## [\(version)] - "
            #expect(changelog.contains(heading), "CHANGELOG.md has no \"\(heading)YYYY-MM-DD\" section for \(version)")
        }
    }

    private struct ChangelogSection {
        let version: String
        let major: Int
        let minor: Int
        var body: [String]
    }

    /// `docs/copy-guide.md`, "Release notes". Entries from before 1.15.0 stay as they shipped.
    private enum Limit {
        static let words = 500
        static let bullets = 16
        static let stockPhrases = [
            "seamless", "effortless", "powerful", "blazing", "supercharge",
            "magical", "revolutionary", "best-in-class", "military-grade", "game-chang",
            "cutting-edge", "next-level", "robust", "elevate", "empower",
            "unleash", "delve", "streamline", "leverag", "like never before",
            "we're excited", "we're thrilled", "whether you're", "say goodbye to", "quality-of-life",
            "various fixes", "various improvements"
        ]
    }

    private func stockPhrases(in text: String) -> [String] {
        let plain = text.replacing(/`[^`]*`/, with: "").replacing("’", with: "'").lowercased()
        let question = plain.contains(/\?(?=\s|$)/)
        return Limit.stockPhrases.filter(plain.contains) + (plain.contains("\u{2014}") ? ["an em dash"] : [])
            + (question ? ["a question"] : [])
    }

    @Test("release entries >= 1.15.0 say what changed, with no stock phrase or em dash")
    func whenReleaseEntryIsRecent_thenItHasNoStockPhrase() throws {
        #expect(stockPhrases(in: "A Seamless shelf \u{2014} whether you’re new") == [
            "seamless",
            "whether you're",
            "an em dash"
        ])
        #expect(stockPhrases(in: "Want more? Look here") == ["a question"])
        #expect(stockPhrases(in: "`robust` stays in code").isEmpty)
        for section in try limitedSections() {
            let found = stockPhrases(in: section.body.joined(separator: "\n"))
            #expect(found.isEmpty, "CHANGELOG.md [\(section.version)] has \(found); name what changed instead")
        }
    }

    private func limitedSections() throws -> [ChangelogSection] {
        try sections().filter { $0.major > 1 || ($0.major == 1 && $0.minor >= 15) }
    }

    @Test("release entries >= 1.15.0 are short enough to read (<= 500 words, <= 16 bullets)")
    func whenReleaseEntryIsRecent_thenItIsShortEnoughToRead() throws {
        let limited = try limitedSections()
        #expect(!limited.isEmpty, "expected at least one changelog entry >= 1.15.0")
        for section in limited {
            let words = section.body.joined(separator: " ").split(whereSeparator: \.isWhitespace)
                .count { $0.contains { $0.isLetter || $0.isNumber } }
            let bullets = section.body.count { $0.hasPrefix("- ") }
            #expect(
                words <= Limit.words,
                "CHANGELOG.md [\(section.version)] has \(words) words; merge small fixes and keep it to \(Limit.words)"
            )
            #expect(
                bullets <= Limit.bullets,
                "CHANGELOG.md [\(section.version)] has \(bullets) bullets; keep it to \(Limit.bullets)"
            )
        }
    }

    @Test("release entries >= 1.13.0 follow Pesto voice (prose opener, no !, <= 20 bullets)")
    func whenReleaseEntryIsRecent_thenFollowsPestoVoice() throws {
        let backtickRegex = try NSRegularExpression(pattern: "`[^`]*`")
        let recent = try sections().filter { $0.major > 1 || ($0.major == 1 && $0.minor >= 13) }
        #expect(!recent.isEmpty, "expected at least one changelog entry >= 1.13.0")
        for section in recent {
            let firstHeadingIndex = section.body.firstIndex { $0.hasPrefix("### ") } ?? section.body.endIndex
            let openerLines = section.body[..<firstHeadingIndex]
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty && $0 != "---" }
            #expect(
                !openerLines.isEmpty,
                "CHANGELOG.md [\(section.version)] must open with a short prose sentence before the first ### heading"
            )
            let joined = section.body.joined(separator: "\n")
            let strippedBody = backtickRegex.stringByReplacingMatches(
                in: joined,
                range: NSRange(joined.startIndex..., in: joined),
                withTemplate: ""
            )
            #expect(
                !strippedBody.contains("!"),
                "CHANGELOG.md [\(section.version)] must not contain exclamation marks (!) outside code spans"
            )
            let bulletCount = section.body.count { $0.hasPrefix("- ") }
            #expect(
                (1...20).contains(bulletCount),
                "CHANGELOG.md [\(section.version)] has \(bulletCount) bullets; keep releases concise (1-20)"
            )
        }
    }

    private func sections() throws -> [ChangelogSection] {
        let root = SourceTree.repositoryRoot
        let changelog = try String(contentsOf: root.appendingPathComponent("CHANGELOG.md"), encoding: .utf8)
        let lines = changelog.components(separatedBy: "\n")
        let headingRegex = try NSRegularExpression(pattern: #"^## \[(\d+)\.(\d+)\.(\d+)\] - "#)

        var sections: [ChangelogSection] = []
        var current: ChangelogSection?
        for line in lines {
            let range = NSRange(line.startIndex..., in: line)
            if let match = headingRegex.firstMatch(in: line, range: range),
               let r1 = Range(match.range(at: 1), in: line),
               let r2 = Range(match.range(at: 2), in: line),
               let r3 = Range(match.range(at: 3), in: line)
            {
                if let active = current { sections.append(active) }
                let major = Int(line[r1]) ?? 0
                let minor = Int(line[r2]) ?? 0
                let patch = Int(line[r3]) ?? 0
                current = ChangelogSection(version: "\(major).\(minor).\(patch)", major: major, minor: minor, body: [])
            } else if current != nil {
                current?.body.append(line)
            }
        }
        if let active = current { sections.append(active) }

        return sections
    }
}
