// SPDX-License-Identifier: MIT
import AppIntents
import AppKit
import PestoCore
import SwiftData

/// Finds a clipboard item whose preview text matches `search`, decrypts it, and
/// writes it to `AppPasteboard.general` so the user can ⌘V it immediately.
///
/// Returns the matched text so it can be used as input in a Shortcuts flow.
struct PasteFromPestoIntent: AppIntent {
    static let title: LocalizedStringResource = "Copy from Pesto"
    static let description = IntentDescription(
        "Finds a clip matching the search text and copies it to the clipboard.",
        categoryName: "Clipboard"
    )

    @Parameter(title: "Search", description: "Text to search for in clipboard history.") var search: String

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let container: ModelContainer = try await MainActor.run {
            guard
                let appState = ScriptingContext.appState,
                let c = appState.historyContainer else { throw PasteFromPestoError.notReady }
            guard ScriptingContext.historyIsAccessible else { throw PasteFromPestoError.locked }
            return c
        }

        let ctx = ModelContext(container)
        var descriptor = FetchDescriptor<ClipboardItem>(
            sortBy: [SortDescriptor(\.timestamp, order: .reverse)]
        )
        descriptor.fetchLimit = 500
        let items = (try? ctx.fetch(descriptor)) ?? []
        let query = search
        // Clips holding a secret are masked on screen; a Shortcut must not be a way round the masking.
        guard let match = items.first(where: { ShortcutClipSearch.matches(
            $0,
            query: query,
            locked: LockedCollections.current()
        ) }) else {
            throw PasteFromPestoError.noMatch(query)
        }

        let matchID = match.id
        let returnValue: String = try await MainActor.run {
            guard let appState = ScriptingContext.appState,
                  let liveContainer = appState.historyContainer else { throw PasteFromPestoError.notReady }
            guard ScriptingContext.historyIsAccessible else { throw PasteFromPestoError.locked }
            let mainContext = liveContainer.mainContext
            var byID = FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.id == matchID })
            byID.fetchLimit = 1
            guard let liveItem = (try? mainContext.fetch(byID))?.first,
                  ShortcutClipSearch.isOffered(
                      liveItem,
                      nsfwMode: NSFWMode.current(),
                      locked: LockedCollections.current()
                  ) else
            {
                throw PasteFromPestoError.noMatch(query)
            }
            guard appState.writeItem(liveItem) != nil else {
                throw PasteFromPestoError.unreadable
            }
            if liveItem.type == .text || liveItem.type == .code, let fullText = liveItem.blob?.decryptedText() {
                return fullText
            }
            return liveItem.displayPreviewText
        }

        return .result(value: returnValue)
    }
}

private enum PasteFromPestoError: Error, CustomLocalizedStringResourceConvertible {
    case notReady
    case locked
    case unreadable
    case noMatch(String)

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .notReady:
            "Pesto is not ready. Open Pesto and try again."
        case .locked:
            "History is locked. Unlock Pesto first."
        case .unreadable:
            "Pesto couldn\u{2019}t open this clip."
        case let .noMatch(query):
            "No clip matching \"\(query)\" was found."
        }
    }
}
