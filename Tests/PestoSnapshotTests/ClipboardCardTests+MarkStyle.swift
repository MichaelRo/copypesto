// SPDX-License-Identifier: MIT
import PestoCore
import SnapshotTesting
import SwiftData
import SwiftUI
import XCTest
@testable import Pesto

/// The color mark style (ADR 0015): a text card takes both tab and tint; a picture takes the tab and never tints; a
/// selected card keeps its chosen tint alongside its selection border; and the ten dots are shapes under Differentiate
/// Without Color.
@MainActor
extension ClipboardCardTests {
    private func markedText(in ctx: ModelContext, _ mark: ClipMark) -> ClipboardItem {
        let item = makeItem(in: ctx, type: .text, preview: "Send the Q4 invoice before Friday")
        item.sourceAppName = "Mail"
        item.mark = mark
        return item
    }

    func test_markedTextCard_inEachAppearance() throws {
        let ctx = try makeContext()
        let item = markedText(in: ctx, .teal)
        snapshotCard(ClipboardCard(item: item, shortcutNumber: 2), named: "both-dark")
        snapshotCard(
            ClipboardCard(item: item, shortcutNumber: 2), named: "both-light",
            colorScheme: .light
        )
    }

    func test_markedPictureCard_showsTheTabAndNeverTints() throws {
        defer { ThumbnailCache.shared.clear() }
        let ctx = try makeContext()
        let item = pictureItem(in: ctx, aspect: 1.5, source: "Preview")
        item.mark = .orange
        snapshotCard(ClipboardCard(item: item, shortcutNumber: 1), named: "both-dark")
        snapshotCard(
            ClipboardCard(item: item, shortcutNumber: 1), named: "both-light",
            colorScheme: .light
        )
    }

    func test_selectedColoredCard_keepsItsTintAndShowsTheTab() throws {
        let ctx = try makeContext()
        let item = markedText(in: ctx, .pink)
        snapshotCard(ClipboardCard(item: item, shortcutNumber: 2, pickNumber: 1), named: "selected-dark")
        snapshotCard(
            ClipboardCard(item: item, shortcutNumber: 2, pickNumber: 1), named: "selected-light",
            colorScheme: .light
        )
    }

    /// One, two and three digits over text, a picture and a color: the number stays readable and the text makes room.
    func test_pickedCards_showTheirNumber() throws {
        defer { ThumbnailCache.shared.clear() }
        let ctx = try makeContext()
        let text = makeItem(
            in: ctx, type: .text, preview: "Send the Q4 invoice before Friday, and copy the whole team on the message"
        )
        let picture = pictureItem(in: ctx, aspect: 1.5, source: "Preview")
        let color = makeItem(in: ctx, type: .color, preview: "#2F7D4F")
        for scheme in [ColorScheme.dark, .light] {
            let row = HStack(spacing: 12) {
                ClipboardCard(item: text, shortcutNumber: 1, pickNumber: 1, hasSelection: true)
                ClipboardCard(item: picture, shortcutNumber: 2, pickNumber: 12, hasSelection: true)
                ClipboardCard(item: color, shortcutNumber: 3, pickNumber: 3, hasSelection: true)
                ClipboardCard(item: text, shortcutNumber: 4, pickNumber: 128, hasSelection: true)
                ClipboardCard(item: text, shortcutNumber: 5, hasSelection: true)
            }
            snapshotCard(
                row, named: scheme == .dark ? "numbers-dark" : "numbers-light", colorScheme: scheme,
                cardSize: CGSize(width: 5 * 200 + 4 * 12, height: 180)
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
