// SPDX-License-Identifier: MIT
import Foundation
import PestoCore

/// The automatic fills iOS offers (the Mac-only `{{app}}` left out) and when New Snippet may save.
enum MobileSnippetPlaceholders {
    private static let macOnlyTokens: Set<String> = ["{{app}}"]

    static let automaticFills: [SnippetPlaceholder] = SnippetDraft.placeholders.filter {
        !macOnlyTokens.contains($0.token)
    }

    static func canSave(text: String) -> Bool {
        SnippetDraft.evaluate(text) == .ready || !FillInParser.detectedVariables(in: text).isEmpty
    }

    static func suggestsSnippet(for text: String) -> Bool {
        SnippetDraft.evaluate(text) == .ready || !FillInParser.detectedVariables(in: text).isEmpty
    }

    static func preparedTextForSave(_ text: String) -> String? {
        let prepared = if SnippetDraft.evaluate(text) != .ready, !FillInParser.detectedVariables(in: text).isEmpty {
            FillInParser.convertingAllVariables(in: text)
        } else {
            text
        }
        return SnippetDraft.evaluate(prepared) == .ready ? prepared : nil
    }
}
