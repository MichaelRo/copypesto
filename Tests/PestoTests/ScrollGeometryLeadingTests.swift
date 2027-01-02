// SPDX-License-Identifier: MIT
import SwiftUI
import Testing
@testable import Pesto

@Suite("A scrolled row counts its content margins")
struct ScrollGeometryLeadingTests {
    /// A 200 pt wide row of `content` points with 4 pt margins, scrolled `distance` from its start.
    private func row(content: CGFloat, distance: CGFloat = 0, isRTL: Bool) -> ScrollGeometry {
        ScrollGeometry(
            contentOffset: CGPoint(x: (isRTL ? 4 : -4) + distance, y: 0),
            contentSize: CGSize(width: content, height: 28),
            contentInsets: EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4),
            containerSize: CGSize(width: 200, height: 28)
        )
    }

    @Test("When a row rests at its start, then it is scrolled by nothing", arguments: [false, true])
    func whenAtStart_thenOffsetIsZero(isRTL: Bool) {
        #expect(row(content: 300, isRTL: isRTL).leadingOffset(isRTL: isRTL) == 0)
        #expect(row(content: 300, distance: 50, isRTL: isRTL).leadingOffset(isRTL: isRTL) == 50)
    }

    @Test("When more than the slack is cut off, then the row hides content at its end", arguments: [false, true])
    func whenContentRunsPastTheEnd_thenItSaysSo(isRTL: Bool) {
        #expect(!row(content: 198, isRTL: isRTL).hidesTrailingContent(isRTL: isRTL, slack: 6))
        #expect(row(content: 199, isRTL: isRTL).hidesTrailingContent(isRTL: isRTL, slack: 6))
        #expect(row(content: 300, distance: 101, isRTL: isRTL).hidesTrailingContent(isRTL: isRTL, slack: 6))
        #expect(!row(content: 300, distance: 102, isRTL: isRTL).hidesTrailingContent(isRTL: isRTL, slack: 6))
    }
}
