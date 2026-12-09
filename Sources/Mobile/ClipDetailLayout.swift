// SPDX-License-Identifier: MIT
import Foundation

/// The detail's order from the top (ADR 0117): a title names the clip, so it sits above the clip's card; the collection
/// and tags, then the note, follow it.
enum ClipDetailLayout {
    enum Section: Hashable {
        case title, content, chips, note, similar
    }

    static let sections: [Section] = [.title, .content, .chips, .note, .similar]
}
