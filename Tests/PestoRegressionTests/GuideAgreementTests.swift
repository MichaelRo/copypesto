// SPDX-License-Identifier: MIT
import Foundation
import Testing

@Suite("Guide agreements and retired terms")
struct GuideAgreementTests {
    private static let validPanes: Set<String> = [
        "General",
        "Shortcuts",
        "Appearance",
        "Privacy",
        "Collections",
        "Snippets",
        "Data"
    ]

    private func guideFiles() throws -> [URL] {
        let docs = SourceTree.repositoryRoot.appendingPathComponent("docs/guide")
        let enumerator = try #require(FileManager.default.enumerator(at: docs, includingPropertiesForKeys: nil))
        let files = enumerator.compactMap { $0 as? URL }.filter { $0.pathExtension == "md" }
        #expect(files.count >= 8, "fewer guide files than expected: \(files.count)")
        return files
    }

    /// The documents outside the guide that tell a person or a contributor where something is: the README and the
    /// reference. `docs/copy-guide.md` is the glossary that names the retired words and `CHANGELOG.md` records what
    /// things used to be called, so neither is read.
    private func otherDocumentFiles() throws -> [URL] {
        let root = SourceTree.repositoryRoot
        let names = [
            "README.md", "CONTRIBUTING.md", "SECURITY.md", "SUPPORT.md", "docs/feature-reference.md",
            "docs/testing.md", "docs/development.md", "docs/design-language.md"
        ]
        let files = names.map { root.appendingPathComponent($0) }
        for file in files {
            #expect(FileManager.default.fileExists(atPath: file.path), "\(file.path) is gone")
        }
        return files
    }

    @Test("every Settings path in the guide names a real pane")
    func settingsPathsNameRealPanes() throws {
        let pattern = try NSRegularExpression(pattern: #"(?<!System\s)Settings\s*→\s*([A-Za-z]+)"#)
        for file in try guideFiles() + otherDocumentFiles() {
            let text = try String(contentsOf: file, encoding: .utf8)
            let range = NSRange(text.startIndex..., in: text)
            for match in pattern.matches(in: text, range: range) {
                guard let paneRange = Range(match.range(at: 1), in: text) else { continue }
                let pane = String(text[paneRange])
                #expect(
                    Self.validPanes.contains(pane),
                    "\(file.lastPathComponent) names invalid settings pane: '\(pane)'"
                )
            }
        }
    }

    @Test("no retired terms appear in the guide, the README or the reference")
    func retiredTermsDoNotAppearInGuide() throws {
        let retiredFile = SourceTree.repositoryRoot.appendingPathComponent("docs/retired-terms.txt")
        let retiredContent = try String(contentsOf: retiredFile, encoding: .utf8)
        let terms = retiredContent
            .split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }

        #expect(!terms.isEmpty, "retired-terms.txt is empty")

        for file in try guideFiles() + otherDocumentFiles() {
            let text = try String(contentsOf: file, encoding: .utf8)
            for term in terms {
                #expect(
                    !text.contains(term),
                    "\(file.lastPathComponent) contains retired term: '\(term)'"
                )
            }
        }
    }

    @Test("README links resolve to existing files and never sit unparsed inside HTML blocks")
    func whenReadmeHasLinks_thenNoneSitInHTMLBlocksAndRelativeTargetsExist() throws {
        let root = SourceTree.repositoryRoot
        let readme = try String(contentsOf: root.appendingPathComponent("README.md"), encoding: .utf8)
        let lines = readme.components(separatedBy: .newlines)

        var inHTMLBlock = false
        for (index, line) in lines.enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                inHTMLBlock = false
                continue
            }
            if trimmed.hasPrefix("<p") || trimmed.hasPrefix("<h1") || trimmed.hasPrefix("<div") {
                inHTMLBlock = true
            }
            if inHTMLBlock {
                #expect(
                    !line.contains("]("),
                    "README.md:\(index + 1) has a Markdown link inside an HTML block (use <a href=\"...\"> instead)"
                )
            }
            if trimmed.hasSuffix("</p>") || trimmed.hasSuffix("</h1>") || trimmed.hasSuffix("</div>") {
                inHTMLBlock = false
            }
        }

        let pattern = try NSRegularExpression(pattern: ##"(?:\]\(|href=")([^"#\s)]+)"##)
        let range = NSRange(readme.startIndex..., in: readme)
        for match in pattern.matches(in: readme, range: range) {
            guard let targetRange = Range(match.range(at: 1), in: readme) else { continue }
            let target = String(readme[targetRange])
            if target.hasPrefix("http://") || target.hasPrefix("https://") { continue }
            let fileURL = root.appendingPathComponent(target)
            #expect(
                FileManager.default.fileExists(atPath: fileURL.path),
                "README.md references missing path: '\(target)'"
            )
        }
    }

    /// Canonical chapter reading order matching `copypesto-website/src/lib/guide.ts` (`GROUPS`).
    private static let canonicalGuideOrder: [String] = [
        "README.md",
        "getting-started.md",
        "moving-from.md",
        "using-pesto.md",
        "iphone-and-ipad.md",
        "shortcuts.md",
        "settings.md",
        "automation.md",
        "privacy-and-security.md",
        "faq.md",
        "troubleshooting.md"
    ]

    private func assertNoRawHTML(in lines: [String], file name: String) throws {
        let rawHTMLTag = try NSRegularExpression(pattern: #"</?[a-zA-Z][a-zA-Z0-9-]*(\s[^>]*)?>|<!--"#)
        var inFence = false
        for (lineIndex, line) in lines.enumerated() {
            if line.trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                inFence.toggle()
                continue
            }
            guard !inFence else { continue }
            let scrubbed = line.replacingOccurrences(of: #"`[^`]*`"#, with: "", options: .regularExpression)
            let match = rawHTMLTag.firstMatch(in: scrubbed, range: NSRange(scrubbed.startIndex..., in: scrubbed))
            #expect(match == nil, "\(name):\(lineIndex + 1) contains raw HTML outside code spans/fences")
        }
    }

    @Test("guide chapters carry GitHub breadcrumb & pager navigation in canonical order with zero raw HTML")
    func whenReadingGuideFiles_thenGitHubNavigationMatchesCanonicalOrder() throws {
        let guideDir = SourceTree.repositoryRoot.appendingPathComponent("docs/guide")
        let actualFiles = try Set(guideFiles().map(\.lastPathComponent))
        #expect(actualFiles == Set(Self.canonicalGuideOrder), "docs/guide files diverged from canonicalGuideOrder")

        let readmeText = try String(contentsOf: guideDir.appendingPathComponent("README.md"), encoding: .utf8)
        let tableLinks = readmeText.split(separator: "\n").compactMap { line -> String? in
            guard line.hasPrefix("| [") else { return nil }
            guard let start = line.range(of: "](")?.upperBound,
                  let end = line[start...].firstIndex(of: ")") else { return nil }
            return String(line[start..<end])
        }
        #expect(tableLinks == Array(Self.canonicalGuideOrder.dropFirst()))

        let pagerRegex = try NSRegularExpression(
            pattern: #"^\[[^\]]+\]\((?:\.\/)?[\w-]+\.md\)(?:\s*[·|]\s*\[[^\]]+\]\((?:\.\/)?[\w-]+\.md\))*$"#
        )

        for (index, name) in Self.canonicalGuideOrder.enumerated() {
            let text = try String(contentsOf: guideDir.appendingPathComponent(name), encoding: .utf8)
            let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
            try assertNoRawHTML(in: lines, file: name)

            let nonEmpty = lines.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            if index > 0 {
                #expect(
                    lines.first == "[← Pesto user guide](README.md)",
                    "\(name) must start with the top GitHub breadcrumb `[← Pesto user guide](README.md)`"
                )
                #expect(
                    nonEmpty.count >= 2 && nonEmpty[1].hasPrefix("# "),
                    "\(name) must place `# H1` immediately after the top GitHub breadcrumb so website stripping works"
                )
            }

            let pager = try #require(nonEmpty.last, "\(name) is empty")
            let separator = nonEmpty.dropLast().last
            #expect(separator == "---", "\(name) must end with a `---` rule above the GitHub pager")
            #expect(
                pagerRegex.firstMatch(in: pager, range: NSRange(pager.startIndex..., in: pager)) != nil,
                "\(name) bottom pager must contain only `.md` links separated by `·` or `|`: \(pager)"
            )
            #expect(
                pager.contains("← ") || pager.contains(" →"),
                "\(name) bottom pager must include directional arrows (`← ` / ` →`) for website stripping"
            )

            if index > 0 {
                let prev = Self.canonicalGuideOrder[index - 1]
                #expect(pager.contains("(\(prev))"), "\(name) pager must link to previous chapter \(prev)")
            }
            if index < Self.canonicalGuideOrder.count - 1 {
                let next = Self.canonicalGuideOrder[index + 1]
                #expect(pager.contains("(\(next))"), "\(name) pager must link to next chapter \(next)")
            }
            if index > 1 {
                #expect(pager.contains("(README.md)"), "\(name) pager must include the index link (README.md)")
            }
        }
    }
}
