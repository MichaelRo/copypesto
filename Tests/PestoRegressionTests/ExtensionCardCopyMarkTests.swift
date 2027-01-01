// SPDX-License-Identifier: MIT
import Foundation
import Testing

@Suite("Where a clip card outside the app shows a copy mark")
struct ExtensionCardCopyMarkTests {
    /// The card faces the keyboard, AutoFill, the share sheet and the widgets draw.
    private static let folders = ["MobileShared", "MobileKeyboard", "MobileAutoFill", "MobileShare", "MobileWidget"]
    /// The keyboard can only copy a picture: the picture face and the search page's pill say so.
    private static let pictureMarks = ["QuickInsertCardFace.swift", "KeyboardMatchPill.swift"]

    private static func drawsCopyMark(_ source: String) -> Bool {
        source.contains(/Image\(\s*systemName:\s*"(doc\.on\.doc|doc\.on\.clipboard|square\.on\.square)/)
    }

    private static func files() throws -> [(name: String, source: String)] {
        try folders.flatMap { try SourceTree.files(in: $0, minimum: 1) }
            .map { try ($0.lastPathComponent, String(contentsOf: $0, encoding: .utf8)) }
    }

    @Test("Only the keyboard's pictures carry the mark, and the app's Copy button is on no extension's card")
    func whenAnExtensionDrawsACard_thenOnlyAPictureSaysCopy() throws {
        let files = try Self.files()
        #expect(files.filter { Self.drawsCopyMark($0.source) }.map(\.name).sorted() == Self.pictureMarks.sorted())
        #expect(files.filter { $0.source.contains("CardCopyButton(") }.map(\.name) == [])
    }

    @Test("Only the keyboard and the picture of it ask for the mark, so an AutoFill card has none")
    func whenTheSharedFaceIsDrawn_thenOnlyTheKeyboardAsksForTheMark() throws {
        let asking = try Self.files().filter { $0.source.contains("copyMark: entry") }.map(\.name)
        #expect(asking.sorted() == ["KeyboardClipKey.swift", "KeyboardSizePreview.swift"])
    }

    /// A button is as large as its contents, and `CardFootLineView` and `ParagraphColumn` keep what does not fit
    /// 10,000 points outside the card. The unit host builds no accessibility tree; the recorder's `openPestoAutoFill`
    /// checks the real frame.
    @Test("An AutoFill card tells VoiceOver its own shape, not one as wide as what it hides")
    func whenAutoFillDrawsACard_thenItsAccessibilityShapeIsTheCards() throws {
        let picker = try #require(Self.files().first { $0.name == "InsertPickerView.swift" }).source
        let card = try #require(picker.range(of: "func cardButton(")).upperBound
        let button = try #require(picker[card...].components(separatedBy: "\n    }\n").first)
        #expect(button.contains(".contentShape(.accessibility, QuickInsertCardFace.shape)"))
    }
}
