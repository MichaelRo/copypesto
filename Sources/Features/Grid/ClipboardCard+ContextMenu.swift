// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Context menu

extension ClipboardCard {
    /// A card covered for a screen share offers only `CardMenuItem.coveredAllowed` (ADR 0003).
    func offers(_ menuItem: CardMenuItem) -> Bool {
        menuItem.isOffered(covered: isCoveredForPrivacy)
    }

    /// The menu's order is `CardMenuModel`'s, the same on the Mac and in the iOS menu: use, open, organize, privacy,
    /// delete, with a divider between groups. This view only draws each row.
    @ViewBuilder
    var cardContextMenu: some View {
        let facts = menuFacts
        let layout = CardMenuModel.layout(for: facts)
        if facts.selectionCount > 1 { Text(CountText.clips(facts.selectionCount)) }
        ForEach(Array(layout.groups.enumerated()), id: \.offset) { index, group in
            if index > 0 { Divider() }
            ForEach(group, id: \.self) { entry in
                menuRow(entry, facts: facts)
            }
        }
    }

    private func key(_ entry: CardMenuEntry, _ facts: CardMenuFacts) -> KeyboardShortcut? {
        CardMenuModel.shortcut(of: entry, in: facts).map(Self.keyboardShortcut)
    }

    static func keyboardShortcut(_ shortcut: CardMenuShortcut) -> KeyboardShortcut {
        switch shortcut {
        case .shiftReturn: KeyboardShortcut(.return, modifiers: .shift)
        case .commandC: KeyboardShortcut("c", modifiers: .command)
        case .commandE: KeyboardShortcut("e", modifiers: .command)
        case .commandY: KeyboardShortcut("y", modifiers: .command)
        case .commandS: KeyboardShortcut("s", modifiers: .command)
        case .commandDelete: KeyboardShortcut(.delete, modifiers: .command)
        }
    }

    @ViewBuilder
    private func menuRow(_ entry: CardMenuEntry, facts: CardMenuFacts) -> some View {
        switch entry {
        case .paste, .pastePlain, .copy, .pasteAs, .copyAs, .pasteAll, .pasteOneByOne:
            useRow(entry, facts: facts)
        case .show, .quickLook, .openLink, .showInFinder, .openWith, .saveImage, .decodeJWT, .barcode, .aiActions:
            openRow(entry, facts: facts)
        case .privacy:
            privacyMenu(facts)
        case .delete:
            Button(role: .destructive) { actions.delete?(item) } label: { Label("Delete", systemImage: "trash") }
                .keyboardShortcut(key(entry, facts))
        default:
            organizeRow(entry)
        }
    }

    @ViewBuilder
    private func useRow(_ entry: CardMenuEntry, facts: CardMenuFacts) -> some View {
        switch entry {
        case .paste:
            Button { actions.paste?(item) } label: { Label("Paste", systemImage: "doc.on.clipboard") }
                .keyboardShortcut(key(entry, facts))
        case .pastePlain:
            Button { actions.pasteAs?(item, .stripFormatting) } label: {
                Label("Paste as Plain Text", systemImage: TextTransform.stripFormatting.symbolName)
            }
            .keyboardShortcut(key(entry, facts))
        case .copy:
            Button { actions.copy?(item) } label: { Label("Copy", systemImage: "doc.on.doc") }
                .keyboardShortcut(key(entry, facts))
        case .pasteAll:
            Button { actions.pasteAll?() } label: { Label("Paste All", systemImage: "text.append") }
        case .pasteOneByOne:
            Button { actions.pasteOneByOne?() } label: {
                Label("Paste One by One", systemImage: "square.stack.3d.up")
            }
        case .pasteAs: pasteAsMenu
        default: copyAsMenu
        }
    }

    @ViewBuilder
    private func openRow(_ entry: CardMenuEntry, facts: CardMenuFacts) -> some View {
        switch entry {
        case .show:
            Button { performShow() } label: { Label("Show", systemImage: "eye") }
                .keyboardShortcut(key(entry, facts))
        case .quickLook:
            Button { actions.quickLook?(item) } label: { Label("Quick Look", systemImage: "eye") }
                .keyboardShortcut(key(entry, facts))
        case .openLink: openLinkRow
        case .showInFinder: showInFinderRow
        case .openWith:
            if let onEntityAction = actions.entityAction {
                EntityMenuSection(text: item.gridPreview, onAction: onEntityAction)
            }
        case .saveImage:
            Button { actions.saveImage?(item) } label: { Label("Save Image", systemImage: "square.and.arrow.down") }
                .keyboardShortcut(key(entry, facts))
        case .decodeJWT:
            if item.sensitivity == .jwt, concealment.allowsDecode {
                Button { decodeJWT() } label: { Label("Decode JWT", systemImage: "curlybraces") }
            }
        case .barcode: barcodeRow
        default:
            if let onAIAction = actions.aiAction {
                AIActionsMenuSection(actions: AIAction.actions(for: item.type), onAction: { onAIAction(item, $0) })
            }
        }
    }

    @ViewBuilder
    private func organizeRow(_ entry: CardMenuEntry) -> some View {
        switch entry {
        case .pin: pinRow
        case .moveToCollection: moveMenu
        case .mark:
            if let setMark = actions.setMark { markMenu(setMark) }
        case .rename:
            Button(action: beginRenamingTitle) {
                Label(item.customTitle == nil ? "Add Title\u{2026}" : "Rename\u{2026}", systemImage: "pencil")
            }
        case .editText:
            if let editText = actions.editText {
                Button { editText(item) } label: { Label("Edit Text\u{2026}", systemImage: "character.cursor.ibeam") }
            }
        case .showDetails:
            if let showDetails = actions.showDetails {
                Button { showDetails(item) } label: { Label("Show Details\u{2026}", systemImage: "info.circle") }
            }
        case .pasteShortcut: pasteShortcutMenu
        case .setExpiry: expiryMenu
        default: EmptyView()
        }
    }

    /// Treat as Secret on an unmasked text, Not a Secret on one the scan's heuristics or the person hid (ADR 0003).
    @ViewBuilder
    func secretChoiceButton(_ choice: SecretChoice) -> some View {
        switch choice {
        case .treatAsSecret:
            if let treatAsSecret = actions.treatAsSecret {
                Button {
                    treatAsSecret(item)
                } label: {
                    Label("Treat as Secret", systemImage: "lock")
                }
            }
        case .notASecret:
            if let notASecret = actions.notASecret {
                Button {
                    notASecret(item)
                } label: {
                    Label("Not a Secret", systemImage: "lock.open")
                }
            }
        }
    }
}
