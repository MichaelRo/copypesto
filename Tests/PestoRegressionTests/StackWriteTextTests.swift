// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore

@Suite("A stack writes what a clip pastes, never what its panel shows")
struct StackWriteTextTests {
    @Test("writeStackItem never writes previewText, which is a secret's mask (ADR 0087)")
    func writerUsesTheTextToWrite() throws {
        let source = try String(
            contentsOf: SourceTree.sources.appendingPathComponent("App/AppState+Paste.swift"), encoding: .utf8
        )
        let start = try #require(source.range(of: "func writeStackItem("))
        let body = source[start.upperBound...].prefix(1200)
        #expect(body.contains("item.textToWrite"))
        #expect(!body.contains("item.previewText"))
    }
}
