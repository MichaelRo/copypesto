// SPDX-License-Identifier: MIT
import Foundation
import PestoCore

/// The clips the size preview in Pesto's settings shows: made up, so the page shows no one's own clips in a
/// screenshot, and there even before the history has any. They come from apps whose colors glow at full strength in
/// light and dark (no yellow, orange or basil green, which the glow mutes), so the preview glows as the keyboard does.
enum KeyboardPreviewSamples {
    static func entries(now: Date = .now) -> [QuickInsertEntry] {
        [
            entry(.pinned, .text, String(localized: "12 Basil Lane, Springfield"), minutes: 900, color: "#FF2D55"),
            entry(.recent, .url, "https://github.com/MichaelRo/copypesto/pull/520", minutes: 2, color: "#1A8CFF"),
            entry(
                .snippets, .text, String(localized: "Thanks, see you at {{time}}"), minutes: 4000, color: "#5856D6",
                snippet: true
            ),
            entry(.recent, .color, "#2E7D4F", minutes: 30),
            entry(
                .recent, .text, "Ingredient\tQty\tPrice\nBasil\t2\t$4.50\nPine nuts\t1\t$12.00",
                minutes: 12, color: "#AF52DE"
            ),
            entry(.recent, .code, "{\"theme\":\"basil\",\"fps\":60,\"sync\":true}", minutes: 60, color: "#147EFB"),
            entry(.recent, .text, "10.0.0.42/24", minutes: 180, color: "#30B0C7"),
            entry(.recent, .text, "🎉🚀✨", minutes: 240, color: "#FF3B30")
        ].map { $0(now) }
    }

    private static func entry(
        _ section: QuickInsertEntry.Section, _ kind: ClipboardType, _ text: String, minutes: Double,
        color: String? = nil, snippet: Bool = false
    )
    -> (Date) -> QuickInsertEntry {
        { now in
            QuickInsertEntry(
                id: UUID(), section: section, kind: kind, title: text, text: text, expandsOnInsert: snippet,
                date: now.addingTimeInterval(-minutes * 60), sourceIsThisDevice: color == nil,
                sourceColorHex: color
            )
        }
    }
}
