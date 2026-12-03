// SPDX-License-Identifier: MIT
import PestoCore
import SwiftData
import SwiftUI
import XCTest
@testable import Pesto

/// A marked card (ADR 0089): a tab flush with the top edge and a dot in the line of facts, on every kind of card. The
/// text cards here use the Tab style, because under Both the tab and the tint already say the color and the dot steps
/// aside (ADR 0103).
@MainActor
extension ClipboardCardTests {
    func test_markedPinnedTextCard_hasATabAndADotBeforeThePin() throws {
        let ctx = try makeContext()
        let item = makeItem(in: ctx, type: .text, preview: "Send the Q4 invoice before Friday", isPinned: true)
        item.sourceAppName = "Mail"
        item.mark = .red
        try withMarkStyle(.tab) {
            snapshotCard(ClipboardCard(item: item, shortcutNumber: 2))
            snapshotCard(ClipboardCard(item: item, shortcutNumber: 2), named: "light", colorScheme: .light)
        }
    }

    func test_markedColorCard_ringsTheDotInTheFillsInk() throws {
        let ctx = try makeContext()
        let item = makeItem(in: ctx, type: .color, preview: "#C9A227")
        item.mark = .yellow
        snapshotCard(ClipboardCard(item: item, shortcutNumber: 4), named: "light", colorScheme: .light)
    }

    func test_markedNarrowCard_withoutColor_keepsTheShape() throws {
        let ctx = try makeContext()
        let item = makeItem(in: ctx, type: .text, preview: "Quarterly numbers for the board", isPinned: true)
        item.sourceAppName = "Numbers"
        item.mark = .purple
        let card = ClipboardCard(item: item, shortcutNumber: 7)
            .environment(\.differentiateWithoutColorOverride, true)
        snapshotCard(card, named: "light", colorScheme: .light, cardSize: CGSize(width: 160, height: 140))
    }

    func test_markedCoveredCard_keepsItsMark() throws {
        let ctx = try makeContext()
        let item = makeItem(in: ctx, type: .text, preview: "launch codes")
        item.mark = .blue
        snapshotCard(ClipboardCard(item: item, shortcutNumber: 1, isPrivacyBlurred: true))
    }
}
