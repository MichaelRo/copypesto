// SPDX-License-Identifier: MIT
import Testing
@testable import Pesto

@Suite("The Clip window's paste-shortcut menu (ADR 0118)")
@MainActor
struct ClipWindowShortcutMenuTests {
    private func titles(_ items: [PopUpMenuItem]) -> [String] {
        items.map {
            switch $0 {
            case let .action(title, _): title
            case let .choice(title, isOn, _): isOn ? "✓ \(title)" : title
            case let .submenu(title, _): "> \(title)"
            case let .header(title): "# \(title)"
            case .divider: "---"
            }
        }
    }

    @Test("a clip without a shortcut is offered the slots the system leaves free, and no Remove")
    func whenNoShortcutIsSet_thenTheFreeSlotsAreOffered() {
        let items = ClipWindowActions.shortcutItems(current: nil, unavailable: [2, 9]) { _ in }

        #expect(titles(items) == [
            "\u{2303}1",
            "\u{2303}3",
            "\u{2303}4",
            "\u{2303}5",
            "\u{2303}6",
            "\u{2303}7",
            "\u{2303}8"
        ])
    }

    @Test("a clip with a shortcut shows it checked and offers Remove Shortcut, which clears the slot")
    func whenAShortcutIsSet_thenItIsCheckedAndCanBeRemoved() {
        var assigned: [Int?] = []
        let items = ClipWindowActions.shortcutItems(current: 3, unavailable: []) { assigned.append($0) }

        #expect(titles(items).contains("✓ \u{2303}3"))
        #expect(titles(items).suffix(2) == ["---", "Remove Shortcut"])
        if case let .action(_, remove) = items.last { remove() }
        if case let .choice(_, _, pick) = items[4] { pick() }
        #expect(assigned == [nil, 5])
    }
}
