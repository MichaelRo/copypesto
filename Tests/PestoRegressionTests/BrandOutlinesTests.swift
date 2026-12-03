// SPDX-License-Identifier: MIT
import Foundation
import Testing

/// ADR 0100: the jar's p and the wordmark are font outlines held once, in `design/master`, and every shipped letter is
/// derived from them. A hand-edited asset, or a generator that draws a letter itself, fails here.
@Suite("The brand outlines")
struct BrandOutlinesTests {
    private let root = SourceTree.repositoryRoot

    private func text(_ path: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    private func geometry() throws -> [String: Any] {
        let data = try Data(contentsOf: root.appendingPathComponent("design/master/pesto-jar-geometry.json"))
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    private func paths(in svg: String) -> [String] {
        svg.matches(of: /<path[^>]* d="([^"]+)"/).map { String($0.output.1) }
    }

    private func letterOutline() throws -> String {
        let p = try #require(try geometry()["p"] as? [String: Any])
        return try "\(#require(p["outerPath"] as? String)) \(#require(p["counterPath"] as? String))"
    }

    private struct Wordmark {
        let path: String
        let width: Double
        let height: Double
    }

    private func wordmark() throws -> Wordmark {
        let mark = try #require(try geometry()["wordmark"] as? [String: Any])
        return try Wordmark(
            path: #require(mark["path"] as? String),
            width: #require(mark["width"] as? Double),
            height: #require(mark["height"] as? Double)
        )
    }

    @Test("every .icon letter layer is one single-colour path cut from the committed outline's p")
    func letterLayersAreTheCommittedP() throws {
        let outline = try letterOutline()
        for icon in ["Pesto", "PestoParmesan", "PestoPineNut", "PestoMortar"] {
            for layer in ["letter.svg", "letter-dark.svg"] {
                let svg = try text("Sources/Resources/\(icon).icon/Assets/\(layer)")
                #expect(paths(in: svg) == [outline], "\(icon) \(layer) is not the committed outline's p")
                #expect(svg.matches(of: /fill="#[0-9A-Fa-f]{6}"/).count == 1, "\(icon) \(layer) has more than one fill")
                #expect(svg.contains("fill-rule=\"evenodd\""))
            }
        }
    }

    @Test("the committed outline jar cuts the same p out of the body")
    func jarOutlineHoldsTheP() throws {
        let jar = try text("design/master/pesto-jar.svg")
        #expect(try jar.contains(letterOutline()))
    }

    @Test("the wordmark is the committed outline's path, one fill, in all four places it ships")
    func wordmarksAreTheCommittedPath() throws {
        let mark = try wordmark()
        let files = [
            "Sources/Resources/Assets.xcassets/PestoWordmark.imageset/PestoWordmark.svg",
            "Sources/Mobile/Resources/Assets.xcassets/PestoWordmark.imageset/PestoWordmark.svg",
            "docs/images/wordmark-light.svg", "docs/images/wordmark-dark.svg"
        ]
        for file in files {
            let svg = try text(file)
            #expect(paths(in: svg) == [mark.path], "\(file) is not the committed outline's wordmark")
            #expect(svg.matches(of: /fill="/).count == 1, "\(file) is not a single fill")
            #expect(svg
                .contains("viewBox=\"0 0 \(mark.width.formatted(.number.grouping(.never))) \(Int(mark.height))\""))
        }
    }

    @Test("the iPhone toolbar's aspect ratio is the wordmark's view box")
    func toolbarAspectRatioMatchesTheViewBox() throws {
        let mark = try wordmark()
        let source = try text("Sources/Mobile/WordmarkMetrics.swift")
        let match = try #require(source.firstMatch(of: /aspectRatio: CGFloat = ([0-9.]+) \/ ([0-9.]+)/))
        let ratio = try #require(Double(match.output.1)) / #require(Double(match.output.2))
        #expect(abs(ratio - mark.width / mark.height) < 0.0005)
    }

    @Test("the generators read the committed outline and draw no letter by hand, and no font file is committed")
    func generatorsReadTheOutlines() throws {
        for script in ["design/source/brand-art.py", "design/source/icon-layers.swift"] {
            #expect(
                try text(script).contains("pesto-jar-geometry.json"),
                "\(script) does not read the committed outline"
            )
        }
        #expect(try !text("design/source/brand-art.py").contains("M324,272"), "the hand-built P is back")
        let fonts = try FileManager.default.subpathsOfDirectory(atPath: root.appendingPathComponent("design").path)
            .filter { ["ttf", "otf", "woff", "woff2"].contains(($0 as NSString).pathExtension.lowercased()) }
        #expect(fonts.isEmpty, "a font file is committed: \(fonts)")
    }
}
