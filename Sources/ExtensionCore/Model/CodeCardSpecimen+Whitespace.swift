// SPDX-License-Identifier: MIT
import Foundation

extension CodeCardSpecimen {
    /// Collapses runs of horizontal whitespace (ASCII spaces, tabs, NBSP, Unicode spaces) and drops invisible
    /// control/format scalars so padded trailing shell commands cannot be pushed off the card face (A4 / M4).
    static func collapseHorizontalWhitespace(_ text: String) -> String {
        var scalars = String.UnicodeScalarView()
        scalars.reserveCapacity(min(text.unicodeScalars.count, 256))
        var pendingSpace = false
        for scalar in text.unicodeScalars {
            let category = scalar.properties.generalCategory
            if category == .control || category == .format || category == .privateUse || category == .surrogate {
                if scalar == "\t", !scalars.isEmpty { pendingSpace = true }
                continue
            }
            if scalar.properties.isWhitespace {
                if !scalars.isEmpty { pendingSpace = true }
                continue
            }
            if pendingSpace {
                scalars.append(" ")
                pendingSpace = false
            }
            scalars.append(scalar)
        }
        return String(scalars)
    }
}
