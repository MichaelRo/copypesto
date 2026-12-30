// SPDX-License-Identifier: MIT
import Foundation

/// A copy that is one JSON object or array, so `@json` finds it and the card shows it as code.
enum JSONText {
    static let language = "json"
    /// Parsing is linear, but a big copy is not worth reading twice: past this it is plain text.
    static let maxCharacters = 100_000

    static func isJSONDocument(_ trimmed: String) -> Bool {
        JSONDepthGuard.parseLenientJSON(trimmed, maxBytes: maxCharacters) != nil
    }
}
