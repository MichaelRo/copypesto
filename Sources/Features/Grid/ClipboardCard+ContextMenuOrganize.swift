// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import SwiftUI

// MARK: - Native menu rows (Organize & Privacy)

extension ClipboardCard {
    func buildMoveToCollectionItem(actions menuActions: CardActions, session: CardMenuSession) -> NSMenuItem {
        let targets = availableCollections.filter { CollectionTargets.accepts(isSmart: $0.isSmart) }
        let filedIn = Set(menuTargets(using: menuActions).map(\.collectionID))
        let submenu = NSMenu(title: String(localized: "Move to Collection"))
        submenu.autoenablesItems = false
        if filedIn != [nil] {
            submenu.addItem(session.item(
                title: String(localized: "All (Remove from Collection)"),
                symbol: CardMenuSymbols.allCollections
            ) { menuActions.moveToCollection?(item, nil) })
            submenu.addItem(.separator())
        }
        for collection in targets {
            let isCurrent = filedIn == [collection.id]
            let displayName = Self.menuCollectionTitle(collection.name)
            let menuItem = session.item(
                title: displayName,
                image: Self.collectionMenuImage(symbolName: collection.symbolName),
                state: isCurrent ? .on : .off,
                isEnabled: !isCurrent
            ) { menuActions.moveToCollection?(item, collection.id) }
            if displayName != collection.name {
                menuItem.toolTip = DisplayTextSanitizer.stripBidiOverrides(collection.name)
            }
            submenu.addItem(menuItem)
        }
        if !targets.isEmpty, menuActions.newCollection != nil {
            submenu.addItem(.separator())
        }
        if let newCollection = menuActions.newCollection {
            submenu.addItem(session.item(
                title: String(localized: "New Collection\u{2026}"),
                symbol: CardMenuSymbols.newCollection
            ) { newCollection(item) })
        }
        return session.submenuItem(
            title: String(localized: "Move to Collection"),
            symbol: CardMenuSymbols.moveToCollection,
            submenu: submenu
        )
    }

    static let maxMenuCollectionTitleLength = 38

    static func menuCollectionTitle(_ raw: String) -> String {
        let cleaned = DisplayTextSanitizer.stripBidiOverrides(raw)
        guard cleaned.count > maxMenuCollectionTitleLength else { return cleaned }
        return String(cleaned.prefix(maxMenuCollectionTitleLength - 1)) + "\u{2026}"
    }

    private static func collectionMenuImage(symbolName: String) -> NSImage? {
        guard CollectionSymbol.isEmoji(symbolName) else {
            return CardMenuSession.symbolImage(symbolName)
        }
        return CardMenuSession.cachedEmojiImage(symbolName)
    }

    /// Finder-style inline dot palette (M6) by default; accessible `Color` submenu under VoiceOver or Differentiate
    /// Without Color.
    func buildMarkItem(
        _ setMark: @escaping @MainActor (ClipboardItem, ClipMark?) -> Void,
        actions menuActions: CardActions,
        accessibleSubmenu: Bool,
        session: CardMenuSession
    )
    -> NSMenuItem {
        let targets = menuTargets(using: menuActions)
        let unique = Set(targets.map(\.mark))
        let currentMark: ClipMark? = unique.count == 1 ? unique.first.flatMap(\.self) : nil
        let hasAnyMark = targets.contains { $0.mark != nil }

        if !accessibleSubmenu {
            let hostItem = NSMenuItem(title: String(localized: "Color"), action: nil, keyEquivalent: "")
            hostItem.view = MarkDotsMenuItemView(currentMark: currentMark) { chosen in
                setMark(item, chosen)
            }
            return hostItem
        }

        let submenu = NSMenu(title: String(localized: "Color"))
        submenu.autoenablesItems = false
        for mark in ClipMark.allCases {
            submenu.addItem(session.item(
                title: mark.name ?? mark.rawValue,
                image: MarkMenuImage.make(mark),
                state: currentMark == mark ? .on : .off
            ) { setMark(item, mark) })
        }
        if hasAnyMark {
            submenu.addItem(.separator())
            submenu.addItem(session.item(title: String(localized: "Remove Color")) { setMark(item, nil) })
        }
        return session.submenuItem(title: String(localized: "Color"), symbol: CardMenuSymbols.mark, submenu: submenu)
    }

    func buildPasteShortcutItem(actions menuActions: CardActions, session: CardMenuSession) -> NSMenuItem {
        let submenu = NSMenu(title: String(localized: "Paste Shortcut"))
        submenu.autoenablesItems = false
        for slot in 1...9 {
            let taken = unavailableHotkeySlots.contains(slot)
            let current = item.pinnedHotkeyIndex == slot
            let title = taken ? "\u{2303}\(slot)  (taken)" : "\u{2303}\(slot)"
            submenu.addItem(session.item(
                title: title,
                symbol: taken ? CardMenuSymbols.shortcutTaken : CardMenuSymbols.pasteShortcut,
                state: current ? .on : .off,
                isEnabled: !taken && !current
            ) { menuActions.assignHotkey?(item, slot) })
        }
        if item.pinnedHotkeyIndex != nil {
            submenu.addItem(.separator())
            submenu.addItem(session.item(
                title: String(localized: "Remove Shortcut"),
                symbol: CardMenuSymbols.removeShortcut
            ) { menuActions.assignHotkey?(item, nil) })
        }
        return session.submenuItem(
            title: String(localized: "Paste Shortcut"),
            symbol: CardMenuSymbols.pasteShortcut,
            submenu: submenu
        )
    }

    func buildExpiryItem(actions menuActions: CardActions, session: CardMenuSession) -> NSMenuItem {
        let submenu = NSMenu(title: String(localized: "Set Expiry"))
        submenu.autoenablesItems = false
        let targets = menuTargets(using: menuActions)
        let isBurn = targets.allSatisfy { $0.expiresAt == .distantPast }
        submenu.addItem(session.item(
            title: String(localized: "Burn After Paste"),
            symbol: CardMenuSymbols.burnAfterPaste,
            state: isBurn ? .on : .off
        ) { menuActions.setExpiry?(item, .distantPast) })
        submenu.addItem(session.item(title: String(localized: "Expire in 1 Hour"), symbol: CardMenuSymbols.setExpiry) {
            menuActions.setExpiry?(item, .now + 3600)
        })
        submenu.addItem(session.item(
            title: String(localized: "Expire in 24 Hours"),
            symbol: CardMenuSymbols.setExpiry
        ) { menuActions.setExpiry?(item, .now + 86_400) })
        submenu.addItem(session.item(
            title: String(localized: "Expire in 1 Week"),
            symbol: CardMenuSymbols.setExpiry
        ) { menuActions.setExpiry?(item, .now + 7 * 86_400) })
        if targets.contains(where: { $0.expiresAt != nil }) {
            submenu.addItem(.separator())
            submenu.addItem(session.item(
                title: String(localized: "Remove Expiry"),
                symbol: CardMenuSymbols.removeExpiry
            ) { menuActions.setExpiry?(item, nil) })
        }
        return session.submenuItem(
            title: String(localized: "Set Expiry"),
            symbol: CardMenuSymbols.setExpiry,
            submenu: submenu
        )
    }

    // MARK: Privacy

    func buildPrivacyItem(
        _ facts: CardMenuFacts,
        actions menuActions: CardActions,
        session: CardMenuSession
    )
    -> NSMenuItem? {
        let submenu = NSMenu(title: String(localized: "Privacy"))
        submenu.autoenablesItems = false
        for entry in CardMenuModel.privacyEntries(facts) {
            switch entry {
            case .markSensitive:
                if let plan = menuActions.sensitivityPlan?(item), !plan.targets.isEmpty,
                   let toggleSensitive = menuActions.toggleSensitive
                {
                    submenu.addItem(session.item(
                        title: plan.makeSensitive
                            ? String(localized: "Mark as Sensitive")
                            : String(localized: "Mark as Not Sensitive"),
                        symbol: plan.makeSensitive ? CardMenuSymbols.hideAgain : CardMenuSymbols.show
                    ) {
                        hideAgain()
                        toggleSensitive(item)
                    })
                }
            case .coverApp:
                if let name = facts.coverAppName, let alwaysCoverApp = menuActions.alwaysCoverApp {
                    submenu.addItem(session.item(
                        title: String(localized: "Always Cover Clips from \(name)"),
                        symbol: CardMenuSymbols.coverApp
                    ) {
                        hideAgain()
                        alwaysCoverApp(item)
                    })
                }
            case .secretChoice:
                let choice: SecretChoice? = facts.selectionCount > 1
                    ? .treatAsSecret : SecretChoice.offered(for: item)
                if let choice, let row = buildSecretChoiceItem(choice, actions: menuActions, session: session) {
                    submenu.addItem(row)
                }
            case .hideAgain:
                let shortcut = CardMenuModel.hideAgainShortcut(in: facts).map(Self.appKitShortcut)
                submenu.addItem(session.item(
                    title: String(localized: "Hide Again"),
                    symbol: CardMenuSymbols.hideAgain,
                    keyEquivalent: shortcut?.key ?? "",
                    modifiers: shortcut?.modifiers ?? []
                ) { performHide() })
            case .setExpiry:
                break
            }
        }
        guard !submenu.items.isEmpty else { return nil }
        return session.submenuItem(
            title: String(localized: "Privacy"),
            symbol: CardMenuSymbols.privacy,
            submenu: submenu
        )
    }

    private func buildSecretChoiceItem(
        _ choice: SecretChoice,
        actions menuActions: CardActions,
        session: CardMenuSession
    )
    -> NSMenuItem? {
        switch choice {
        case .treatAsSecret:
            guard let treatAsSecret = menuActions.treatAsSecret else { return nil }
            return session.item(title: String(localized: "Treat as Secret"), symbol: CardMenuSymbols.treatAsSecret) {
                treatAsSecret(item)
            }
        case .notASecret:
            guard let notASecret = menuActions.notASecret else { return nil }
            return session.item(title: String(localized: "Not a Secret"), symbol: CardMenuSymbols.notASecret) {
                notASecret(item)
            }
        }
    }
}
