// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import SnapshotTesting
import SwiftData
import SwiftUI
import XCTest
@testable import Pesto

/// The hover card for each kind of clip, in light and dark. Baselines are OS-specific (see `ClipboardCardTests`).
@MainActor
final class CardDetailPopoverTests: XCTestCase {
    /// The footer date is drawn in the locale and zone the baselines were recorded in, so they hold on any Mac.
    private static var baselineCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_US")
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        return calendar
    }

    private func makeItem(_ type: ClipboardType, preview: String, language: String? = nil) throws -> ClipboardItem {
        let container = try ModelContainerSetup.makeInMemory()
        let ctx = ModelContext(container)
        let item = ClipboardItem(
            type: type, sourceAppName: "Xcode", previewText: preview, contentHash: UUID().uuidString,
            byteSize: preview.utf8.count, deviceID: "test-device", sequenceNumber: 1
        )
        item.detectedLanguage = language
        item.timestamp = Date(timeIntervalSince1970: 1_700_000_000)
        ctx.insert(item)
        return item
    }

    private func snapshot(
        _ item: ClipboardItem, collection: String? = nil, scheme: ColorScheme = .light,
        file: StaticString = #filePath, testName: String = #function, line: UInt = #line
    ) {
        let clip = HoverClip(item: item)
        let highlighted = clip.type == .code
            ? CodeHighlighter.highlight(clip.text, language: clip.detectedLanguage).attributedString : nil
        let root = CardDetailPopover(clip: clip, collectionName: collection, highlighted: highlighted)
            .padding(20)
            .background(scheme == .light ? Color(red: 0.92, green: 0.85, blue: 0.71) : Color(white: 0.13))
            .environment(\.colorScheme, scheme)
            .environment(\.locale, Locale(identifier: "en_US"))
            .environment(\.calendar, Self.baselineCalendar)
        let controller = NSHostingController(rootView: root.inBrandAccent())
        controller.view.appearance = NSAppearance(named: scheme == .light ? .aqua : .darkAqua)
        withSnapshotTesting(record: .missing) {
            assertSnapshot(
                of: controller, as: .image(size: CGSize(width: 360, height: 420)),
                file: file, testName: testName, line: line
            )
        }
    }

    func test_text() throws {
        try snapshot(makeItem(
            .text,
            preview: "Dinner is at 7:30. Bring the basil from the balcony, the good olive oil."
        ))
    }

    func test_text_dark() throws {
        try snapshot(
            makeItem(.text, preview: "Dinner is at 7:30. Bring the basil from the balcony."), collection: "Recipes",
            scheme: .dark
        )
    }

    func test_code() throws {
        try snapshot(makeItem(
            .code,
            preview: "def pesto(basil, nuts, oil=0.5):\n    paste = grind(basil + nuts)\n    return paste.fold(oil)",
            language: "Python"
        ))
    }

    func test_code_longLine_fadesAtTheRightEdge() throws {
        let line = "let recipe = Recipe(name: \"Pesto\", ingredients: [\"basil\", \"pine nuts\", \"parmesan\"])"
        try snapshot(makeItem(.code, preview: line + "\nprint(recipe)", language: "Swift"))
    }

    func test_code_dark() throws {
        try snapshot(
            makeItem(.code, preview: "func pesto() -> Int {\n    return 42\n}", language: "Swift"), scheme: .dark
        )
    }

    func test_longText_scrollsInsideTheCap() throws {
        let sentence = "Start the pine nuts in a dry pan and do not walk away. "
        try snapshot(makeItem(.text, preview: String(repeating: sentence, count: 14)))
    }

    func test_link() throws {
        try snapshot(makeItem(.url, preview: "https://kitchen.example/recipes/pesto"))
    }

    func test_color() throws {
        try snapshot(makeItem(.color, preview: "#529D6E"))
    }

    func test_secret() throws {
        let container = try ModelContainerSetup.makeInMemory()
        let ctx = ModelContext(container)
        let item = ClipboardItem(
            type: .text, sourceAppName: "Terminal", previewText: "API key •••• (40 characters hidden)",
            sensitivity: .apiKey, sensitivityMaskedPreview: "API key •••• (40 characters hidden)",
            contentHash: UUID().uuidString, byteSize: 40, deviceID: "test-device", sequenceNumber: 1
        )
        item.timestamp = Date(timeIntervalSince1970: 1_700_000_000)
        ctx.insert(item)
        snapshot(item)
    }

    func test_text_titled() throws {
        let item = try makeItem(
            .text,
            preview: "Dinner is at 7:30. Bring the basil from the balcony, the good olive oil."
        )
        item.customTitle = "Shopping list"
        snapshot(item)
        snapshot(item, scheme: .dark)
    }

    func test_text_hebrew_rtl() throws {
        let item = try makeItem(
            .text,
            preview: "ארוחת ערב בשעה 19:30. להביא בזיליקום מהמרפסת ושמן זית טוב.\nשלום"
        )
        snapshot(item)
    }

    func test_code_titled() throws {
        let item = try makeItem(
            .code,
            preview: "def pesto(basil, nuts, oil=0.5):\n    paste = grind(basil + nuts)\n    return paste.fold(oil)",
            language: "Python"
        )
        item.customTitle = "Pesto helper"
        snapshot(item)
    }

    func test_copyTextButton_whenAtRest_thenItsWashHugsTheLabel() {
        func width(of view: some View) -> CGFloat {
            NSHostingController(rootView: view.inBrandAccent()).view.fittingSize.width
        }
        let label = width(of: Text("Copy Text").scaledFont(size: 11, weight: .semibold))
        let button = width(of: HoverCardCopyButton(quiet: .gray, copy: { true }))

        XCTAssertEqual(
            button, label + 2 * HoverCardCopyButton.washInset - HoverCardCopyButton.trailingBleed, accuracy: 1,
            "the wash is the label plus \(HoverCardCopyButton.washInset) pt on each side"
        )
    }
}
