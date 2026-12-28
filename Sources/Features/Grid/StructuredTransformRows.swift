// SPDX-License-Identifier: MIT
import AppKit
import PestoCore

/// The JSON and Markdown rows at the top of Paste As and Copy As. What a clip qualifies for is worked out when
/// the menu opens, because it reads the clip (a spreadsheet copy is parsed, a table is converted) and a card update
/// must not pay for that.
@MainActor
struct StructuredTransformRows {
    let item: ClipboardItem
    let entries: [TextTransform]
    let perform: ((ClipboardItem, TextTransform) -> Void)?

    func append(to menu: NSMenu, via session: CardMenuSession, addTrailingDivider: Bool) {
        guard !entries.isEmpty, let perform else { return }
        for transform in entries {
            menu.addItem(session.item(title: transform.rawValue, symbol: transform.symbolName) {
                perform(item, transform)
            })
        }
        if addTrailingDivider {
            menu.addItem(.separator())
        }
    }
}
