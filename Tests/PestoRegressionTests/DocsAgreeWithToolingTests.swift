// SPDX-License-Identifier: MIT
import Foundation
import Testing

/// The analytics-SDK list differed in four places and `make verify` was said to take 4, 25 and 40 minutes.
/// A claim that lives in more than one file is pinned here.
@Suite("Docs agree with the tooling")
struct DocsAgreeWithToolingTests {
    private func text(_ relative: String) throws -> String {
        try String(contentsOf: SourceTree.repositoryRoot.appendingPathComponent(relative), encoding: .utf8)
    }

    private func shellList(in relative: String) throws -> Set<String> {
        let source = try text(relative)
        let expression = try NSRegularExpression(pattern: #"forbidden=\(([^)]*)\)"#)
        let range = NSRange(source.startIndex..., in: source)
        let match = try #require(expression.firstMatch(in: source, range: range), "no forbidden=(…) in \(relative)")
        let list = try #require(Range(match.range(at: 1), in: source))
        return Set(source[list].split(separator: " ").map(String.init))
    }

    @Test("AGENTS.md names every analytics SDK that CI greps for")
    func analyticsListsAgree() throws {
        let ci = try shellList(in: ".github/workflows/ci.yml")
        #expect(ci.count >= 11, "the list was not read")
        let claude = try text("AGENTS.md")
        for name in ci {
            #expect(claude.contains("`\(name)`"), "AGENTS.md does not name \(name)")
        }
    }

    @Test("the git hooks take seconds: neither builds or tests, which CI does")
    func hooksStayFast() throws {
        for hook in [".githooks/pre-commit", ".githooks/pre-push"] {
            let script = try text(hook)
            for slow in ["swift test", "swift build", "xcodebuild", "verify.sh"] {
                #expect(!script.contains(slow), "\(hook) runs \(slow)")
            }
        }
        #expect(try text(".githooks/pre-push").contains("gitleaks"), "a pushed secret is public before CI runs")
    }

    @Test("the full gate is described with one duration everywhere")
    func gateDurationAgrees() throws {
        for file in ["AGENTS.md", "Makefile", "docs/testing.md"] {
            #expect(try text(file).contains("about an hour"), "\(file) gives another duration for the full gate")
        }
    }
}
