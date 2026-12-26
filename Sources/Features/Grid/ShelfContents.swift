// SPDX-License-Identifier: MIT
import Foundation
import PestoCore

/// What the shelf shows and what is selected on it. A reference, because a card keeps the first `CardActions` it was
/// given (they always compare equal, or every card would redraw when the focus moves) and SwiftUI gives a closure that
/// runs while a menu is built the `@State` values of that moment: the menu of a new clip found no clip and offered
/// Unpin.
@MainActor
@Observable
final class ShelfContents {
    var filteredItems: [ClipboardItem] = []
    var filteredIDs: [UUID] = []
    var selection = GridSelection()
}
