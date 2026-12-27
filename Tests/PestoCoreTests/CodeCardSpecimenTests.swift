// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore

@Suite("CodeCardSpecimen semantic lenses and 3-tone syntax tokenization")
struct CodeCardSpecimenTests {
    @Test("minified and pretty JSON objects parse into key-value tables with total key count")
    func whenJSONObjectParsed_thenProducesKeyValueTable() {
        let minified = #"{"env":"prod","replicas":3,"tls":true,"meta":{"region":"eu"}}"#
        if case let .jsonObject(pairs, totalKeys) = CodeCardSpecimen.parse(minified, language: "json") {
            #expect(totalKeys == 4)
            #expect(pairs.contains(.init(key: "env", value: "prod")))
            #expect(pairs.contains(.init(key: "replicas", value: "3")))
            #expect(pairs.contains(.init(key: "tls", value: "true")))
            #expect(pairs.contains(.init(key: "meta", value: "{ 1 key }")))
        } else {
            Issue.record("Expected jsonObject specimen")
        }
    }

    @Test("CLI commands split binary and arguments cleanly")
    func whenCLIParsed_thenSplitsBinaryAndArgs() {
        if case let .cli(commands) = CodeCardSpecimen.parse("$ git checkout -b feat/cards", language: "bash") {
            #expect(commands == [.init(binary: "git", arguments: "checkout -b feat/cards")])
        } else {
            Issue.record("Expected cli specimen")
        }
    }

    @Test("unified diffs skip git boilerplate and classify added/removed/hunk lines")
    func whenDiffParsed_thenStripsBoilerplateAndLabelsLines() {
        let diff = """
        diff --git a/Card.swift b/Card.swift
        index 111111..222222 100644
        --- a/Card.swift
        +++ b/Card.swift
        @@ -10,2 +10,2 @@
        -let old = 1
        +let fresh = 2
        """
        if case let .diff(lines) = CodeCardSpecimen.parse(diff) {
            #expect(lines.count == 3)
            #expect(lines[0].kind == .hunk)
            #expect(lines[1] == .init(kind: .removed, text: "let old = 1"))
            #expect(lines[2] == .init(kind: .added, text: "let fresh = 2"))
        } else {
            Issue.record("Expected diff specimen")
        }
    }

    @Test("error stack traces pin the error headline and extract file frames")
    func whenErrorTraceParsed_thenPinsHeadlineAndFrames() {
        let trace = """
        TypeError: Cannot read properties of undefined
            at renderCard (Shelf.ts:42:10)
            at mount (App.ts:12:3)
        """
        if case let .errorTrace(headline, frames) = CodeCardSpecimen.parse(trace) {
            #expect(headline == "TypeError: Cannot read properties of undefined")
            #expect(frames.count == 2)
        } else {
            Issue.record("Expected errorTrace specimen")
        }
    }

    @Test("generic code dedents common leading spaces and produces 3-tone keyword/string/comment spans")
    func whenGenericCodeParsed_thenDedentsAndTokenizes() {
        let indented = "        func hello() {\n            let s = \"hi\" // greet\n        }"
        if case let .highlighted(lines) = CodeCardSpecimen.parse(indented, language: "swift") {
            #expect(lines.count == 3)
            #expect(lines[0].first == .init(tone: .keyword, text: "func"))
            #expect(lines[1].contains(.init(tone: .keyword, text: "let")))
            #expect(lines[1].contains(.init(tone: .string, text: "\"hi\"")))
            #expect(lines[1].contains(.init(tone: .comment, text: "// greet")))
        } else {
            Issue.record("Expected highlighted specimen")
        }
    }
}
