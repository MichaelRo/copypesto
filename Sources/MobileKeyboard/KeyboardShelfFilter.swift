// SPDX-License-Identifier: MIT
import Foundation
import PestoExtensionCore
import PestoMobileUI

/// What the search page left on the shelf (ADR 0022): the words typed, or what Ask found in a question. Both
/// live and die the same way, under one term chip.
enum KeyboardShelfFilter: Equatable {
    case words(String)
    case asked(question: String, query: AskPestoQuery)

    /// What the chip's tap puts back in the field: the words, or the question as it was typed.
    var reopensWith: String {
        switch self {
        case let .words(words): words
        case let .asked(question, _): question
        }
    }

    var title: String {
        switch self {
        case let .words(words): words
        case let .asked(_, query): query.summary
        }
    }

    func entries(in menu: KeyboardMenu, now: Date = .now) -> [QuickInsertEntry] {
        switch self {
        case let .words(words):
            menu.entries(matching: words)
        case let .asked(_, query):
            menu.entries(
                keywords: query.keywords,
                types: query.types,
                range: query.range,
                remoteOnly: query.remoteOnly,
                sensitiveOnly: query.sensitiveOnly,
                now: now
            )
        }
    }
}
