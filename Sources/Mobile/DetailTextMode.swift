// SPDX-License-Identifier: MIT
import Foundation

/// How the detail's card holds a clip's text (ADR 0116): typed into where it is shown, or only shown (a picture, a
/// covered clip). A text too long to lay out whole shows its beginning and opens the editor only on request.
enum DetailTextMode: Equatable {
    case inPlace
    case onRequest
    case readOnly

    static func make(canEdit: Bool, text: String?) -> DetailTextMode {
        guard canEdit, let text else { return .readOnly }
        return DetailText.make(text).isTruncated ? .onRequest : .inPlace
    }
}
