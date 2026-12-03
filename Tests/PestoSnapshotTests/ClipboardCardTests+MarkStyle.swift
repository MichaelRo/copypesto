// SPDX-License-Identifier: MIT
import PestoCore
import SnapshotTesting
import SwiftData
import SwiftUI
import XCTest
@testable import Pesto

/// The mark style (ADR 0095): a text card takes the tab, the tint or both; a picture takes the tab in every style; a
/// selected card sets its tint aside; and the ten dots are shapes under Differentiate Without Color.
@MainActor
extension ClipboardCardTests {
    private func withMarkStyle(_ choice: MarkStyleChoice, _ body: () throws -> Void) rethrows {
        let previous = AppDefaults.store.value(for: Setting.markStyle)
        AppDefaults.store.set(choice.rawValue, for: Setting.markStyle)
        defer { AppDefaults.store.set(previous, for: Setting.markStyle) }
        try body()
    }

    private func markedText(in ctx: ModelContext, _ mark: ClipMark) -> ClipboardItem {
        let item = makeItem(in: ctx, type: .text, preview: "Send the Q4 invoice before Friday")
        item.sourceAppName = "Mail"
        item.mark = mark
        return item
    }

    func test_markedTextCard_inEachStyle() throws {
        let ctx = try makeContext()
        let item = markedText(in: ctx, .teal)
        for choice in MarkStyleChoice.allCases {
            try withMarkStyle(choice) {
                snapshotCard(ClipboardCard(item: item, shortcutNumber: 2), named: "\(choice.rawValue)-dark")
                snapshotCard(
                    ClipboardCard(item: item, shortcutNumber: 2), named: "\(choice.rawValue)-light",
                    colorScheme: .light
                )
            }
        }
    }

    func test_markedPictureCard_showsTheTabInEveryStyleAndNeverTints() throws {
        defer { ThumbnailCache.shared.clear() }
        let ctx = try makeContext()
        let item = pictureItem(in: ctx, aspect: 1.5, source: "Preview")
        item.mark = .orange
        for choice in MarkStyleChoice.allCases {
            try withMarkStyle(choice) {
                snapshotCard(ClipboardCard(item: item, shortcutNumber: 1), named: "\(choice.rawValue)-dark")
                snapshotCard(
                    ClipboardCard(item: item, shortcutNumber: 1), named: "\(choice.rawValue)-light",
                    colorScheme: .light
                )
            }
        }
    }

    func test_selectedTintedCard_setsItsTintAsideAndShowsTheTab() throws {
        let ctx = try makeContext()
        let item = markedText(in: ctx, .pink)
        try withMarkStyle(.tint) {
            snapshotCard(ClipboardCard(item: item, shortcutNumber: 2, isSelected: true), named: "tint-selected-dark")
            snapshotCard(
                ClipboardCard(item: item, shortcutNumber: 2, isSelected: true), named: "tint-selected-light",
                colorScheme: .light
            )
        }
    }

    func test_tenMarks_underDifferentiateWithoutColor_drawTenShapes() {
        let row = VStack(spacing: 10) {
            ForEach([false, true], id: \.self) { dark in
                HStack(spacing: 8) {
                    ForEach(ClipMark.allCases, id: \.rawValue) { mark in
                        let display = CardMarkDisplay(
                            mark: mark, differentiateWithoutColor: true, increaseContrast: false
                        )
                        if let display {
                            MarkGlyph(
                                fill: display.fill(dark: dark), stroke: display.stroke(dark: dark),
                                ring: dark ? Color(white: 0.12) : .white, diameter: display.dotDiameter * 2.4,
                                ringWidth: display.ringWidth * 2.4, figure: display.figure
                            )
                        }
                    }
                }
                .padding(10)
                .background(dark ? Color(white: 0.12) : .white)
            }
        }
        .padding(12)
        let controller = NSHostingController(rootView: row)
        withSnapshotTesting(record: .missing) {
            assertSnapshot(of: controller, as: .image(size: CGSize(width: 420, height: 110)))
        }
    }
}
