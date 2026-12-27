// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore

@Suite("What a card shows of a snippet")
struct SnippetCardTextTests {
    private func names(in template: String) -> [String] {
        let shown = SnippetCardText.attributed(template)
        return shown.runs.filter { $0.inlinePresentationIntent == .stronglyEmphasized }
            .map { String(shown[$0.range].characters) }
    }

    @Test("a question shows its name and a choice shows its options")
    func whenASnippetAsks_thenTheNamesAreShown() {
        let template = #"{{input:Guest}}, pesto night is on {{choice:Day options="Friday|Saturday"}}"#
        #expect(SnippetCardText.plain(template) == "Guest, pesto night is on Friday or Saturday")
        #expect(names(in: template) == ["Guest", "Friday or Saturday"])
    }

    @Test("a fill shows a plain word", arguments: [
        ("{{date}}", "date"), ("{{date:dmy}}", "date"), ("{{date+1d}}", "date"), ("{{isodate}}", "date"),
        ("{{time}}", "time"), ("{{datetime}}", "date and time"), ("{{weekday}}", "weekday"),
        ("{{clipboard}}", "clipboard"), ("{{selection}}", "selected text"), ("{{app}}", "app name"),
        ("{{uuid}}", "new ID")
    ])
    func whenASnippetFillsItself_thenAPlainWordIsShown(token: String, name: String) {
        #expect(SnippetCardText.plain("On \(token).") == "On \(name).")
        #expect(names(in: token) == [name])
    }

    @Test("the caret and the ends of an optional section leave nothing behind")
    func whenATokenPrintsNothing_thenNothingIsShown() {
        #expect(SnippetCardText.plain("Hi {{cursor}}there") == "Hi there")
        #expect(SnippetCardText.plain("Hi{{optional:PS}} and thanks{{/optional}}.") == "Hi and thanks.")
    }

    @Test("a token Pesto doesn't know pastes as typed, so it is shown as typed")
    func whenATokenIsUnknown_thenItStays() {
        #expect(SnippetCardText.plain("Hi {{name}}, {{input:}}") == "Hi {{name}}, {{input:}}")
        #expect(names(in: "Hi {{name}}").isEmpty)
    }

    @Test("a preview cut inside a token ends before it; a short text that ends that way is left alone")
    func whenAPreviewEndsInsideAToken_thenItIsDropped() {
        let long = String(repeating: "word ", count: 40)
        #expect(SnippetCardText.plain(long + "{{input:Gue") == long)
        #expect(SnippetCardText.plain("open {{input:Gue") == "open {{input:Gue")
    }

    @Test("only a pinned clip with tokens is a snippet; any other clip shows its text")
    func whenAClipIsNotASnippet_thenItsTextIsShown() {
        let item = ClipboardItem(
            type: .text, previewText: "Hi {{input:Guest}}", contentHash: "h", byteSize: 18, deviceID: "this",
            sequenceNumber: 1
        )
        #expect(item.cardText == "Hi {{input:Guest}}")
        item.isPinned = true
        #expect(item.cardText == "Hi Guest")
    }

    @Test("a cut token is dropped from the whole preview, however short its last paragraph")
    func whenALongPreviewEndsInACutToken_thenItsLastParagraphShowsNone() {
        let preview = String(repeating: "word ", count: 60) + "\nDear {{input:Gue"
        #expect(SnippetCardText.withoutCutToken(preview).hasSuffix("\nDear "))
    }

    @Test(
        "a widget speaks and draws a pinned snippet by its names, and any other clip as it is",
        arguments: [true, false]
    )
    func whenAWidgetShowsASnippet_thenItUsesTheNames(isPinned: Bool) {
        let clip = WidgetClip(
            id: UUID(), kind: .text, text: "Hi {{input:Guest}}", source: nil, date: .now, isPinned: isPinned
        )
        #expect(clip.shownText == (isPinned ? "Hi Guest" : "Hi {{input:Guest}}"))
    }
}
