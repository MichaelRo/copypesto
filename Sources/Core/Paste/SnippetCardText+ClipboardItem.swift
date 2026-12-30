// SPDX-License-Identifier: MIT
import Foundation

public extension ClipboardItem {
    /// The clip's text as its card shows it and VoiceOver reads it: a snippet by its names.
    var cardText: String {
        isTemplate ? SnippetCardText.plain(gridPreview) : gridPreview
    }
}
