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
            // Preserve U+200D (ZWJ) so multi-scalar emoji sequences stay intact; bidi overrides are stripped upstream.
            if scalar.value == 0x200D {
                if pendingSpace {
                    scalars.append(" ")
                    pendingSpace = false
                }
                scalars.append(scalar)
                continue
            }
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

    static func joinContinuations(_ trimmed: String) -> [String] {
        var joined: [String] = []
        var buffer = ""
        for raw in trimmed.components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty, !line.hasPrefix("#") else { continue }
            let trailingSlashes = line.reversed().prefix { $0 == "\\" }.count
            if trailingSlashes % 2 == 1 {
                buffer += String(line.dropLast()).trimmingCharacters(in: .whitespacesAndNewlines) + " "
            } else {
                joined.append((buffer + line).trimmingCharacters(in: .whitespacesAndNewlines))
                buffer = ""
            }
        }
        if !buffer.isEmpty { joined.append(buffer.trimmingCharacters(in: .whitespacesAndNewlines)) }
        return joined
    }
}
