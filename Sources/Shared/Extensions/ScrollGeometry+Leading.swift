// SPDX-License-Identifier: MIT
import SwiftUI

extension ScrollGeometry {
    /// How far a row with content margins is scrolled from its start. Both directions count from the leading edge, but
    /// a
    /// right-to-left row rests at plus its margin, and a left-to-right one at minus.
    func leadingOffset(isRTL: Bool) -> CGFloat {
        max(0, contentOffset.x + (isRTL ? -contentInsets.leading : contentInsets.leading))
    }

    /// Whether more than `slack` of the row, margins included, is still past the trailing edge.
    func hidesTrailingContent(isRTL: Bool, slack: CGFloat) -> Bool {
        let total = contentSize.width + contentInsets.leading + contentInsets.trailing
        return leadingOffset(isRTL: isRTL) + containerSize.width < total - slack
    }
}
