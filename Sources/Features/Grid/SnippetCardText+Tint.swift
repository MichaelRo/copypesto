// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

extension SnippetCardText {
    /// A snippet's words with its names in the accent, as its editor draws them (ADR 0016).
    static func tinted(_ template: String, _ accent: Color) -> AttributedString {
        var result = attributed(template)
        for run in result.runs where run.inlinePresentationIntent == .stronglyEmphasized {
            result[run.range].foregroundColor = accent
        }
        return result
    }
}
