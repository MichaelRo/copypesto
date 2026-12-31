// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Native AppKit Context Menu

extension ClipboardCard {
    /// Registers this card's live menu builder with `GridView`'s single shelf-level `CardMenuAnchor` so right-clicks,
    /// `⌘K`, and VoiceOver open native `NSMenu`s with zero per-card `NSViewRepresentable` overhead.
    func registerMenuProvider() {
        focusAnchor?.registerProvider(
            for: item.id,
            provider: .init(
                token: menuToken,
                isEnabled: { !isRenamingTitle },
                onWillOpen: closeDetailForGood,
                buildMenu: { buildNativeContextMenu(anchorView: $0, useAccessibleColorSubmenu: $1 ? true : nil) }
            )
        )
    }

    func openAccessibilityMenu() {
        focusAnchor?.showMenu(for: item.id, context: "voiceOver")
    }

    @MainActor
    struct MenuBuildContext {
        let facts: CardMenuFacts
        let actions: CardActions
        let menu: NSMenu
        let anchorView: NSView
        let accessibleColor: Bool
        let session: CardMenuSession
        let revealableFiles: [URL]
    }

    /// A card covered for a screen share offers only `CardMenuItem.coveredAllowed` (ADR 0003).
    func offers(_ menuItem: CardMenuItem) -> Bool {
        menuItem.isOffered(covered: isCoveredForPrivacy)
    }

    /// Builds the card's native `NSMenu` synchronously on demand from `CardMenuModel` (use, open, organize, privacy,
    /// delete), with zero work performed during SwiftUI `body` evaluation.
    func buildNativeContextMenu(
        anchorView: NSView,
        actions menuActions: CardActions? = nil,
        useAccessibleColorSubmenu: Bool? = nil
    )
    -> NSMenu {
        let resolvedActions = menuActions ?? actions
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.allowsContextMenuPlugIns = false
        let session = CardMenuSession()
        session.attach(to: menu)

        let files = item.type == .file ? computeRevealableFiles() : []
        let facts = menuFacts(using: resolvedActions, revealableFiles: files)
        let layout = CardMenuModel.layout(for: facts)
        let ctx = MenuBuildContext(
            facts: facts,
            actions: resolvedActions,
            menu: menu,
            anchorView: anchorView,
            accessibleColor: useAccessibleColorSubmenu ?? prefersAccessibleColorSubmenu,
            session: session,
            revealableFiles: files
        )

        if facts.selectionCount > 1 {
            menu.addItem(NSMenuItem.sectionHeader(title: CountText.clips(facts.selectionCount)))
        }

        var hasEmittedGroup = false
        for group in layout.groups {
            let groupItems = group.flatMap { buildMenuItems(for: $0, ctx: ctx) }
            guard !groupItems.isEmpty else { continue }
            if hasEmittedGroup {
                menu.addItem(.separator())
            }
            for item in groupItems {
                menu.addItem(item)
            }
            hasEmittedGroup = true
        }
        return menu
    }

    private var prefersAccessibleColorSubmenu: Bool {
        NSWorkspace.shared.isVoiceOverEnabled
            || (differentiateWithoutColorOverride ?? systemDifferentiateWithoutColor)
    }

    static func appKitShortcut(_ shortcut: CardMenuShortcut) -> (key: String, modifiers: NSEvent.ModifierFlags) {
        switch shortcut {
        case .shiftReturn: ("\r", [.shift])
        case .commandC: ("c", [.command])
        case .commandE: ("e", [.command])
        case .commandY: ("y", [.command])
        case .commandS: ("s", [.command])
        case .commandI: ("i", [.command])
        case .commandP: ("p", [.command])
        case .shiftCommandP: ("p", [.command, .shift])
        case .commandDelete: ("\u{08}", [.command])
        }
    }

    private func makeItem(
        _ entry: CardMenuEntry,
        title: String,
        symbol: String,
        ctx: MenuBuildContext,
        action: @escaping () -> Void
    )
    -> NSMenuItem {
        let shortcut = CardMenuModel.shortcut(of: entry, in: ctx.facts).map(Self.appKitShortcut)
        return ctx.session.item(
            title: title,
            symbol: symbol,
            keyEquivalent: shortcut?.key ?? "",
            modifiers: shortcut?.modifiers ?? [],
            action: action
        )
    }

    private func buildMenuItems(for entry: CardMenuEntry, ctx: MenuBuildContext) -> [NSMenuItem] {
        switch entry {
        case .paste, .pastePlain, .copy, .pasteAs, .copyAs, .pasteAll, .pasteOneByOne:
            buildUseItems(entry, ctx: ctx)
        case .show, .hideAgain, .quickLook, .openLink, .showInFinder, .openWith, .saveImage, .decodeJWT, .barcode,
             .aiActions, .share:
            buildOpenItems(entry, ctx: ctx)
        case .privacy:
            buildPrivacyItem(ctx.facts, actions: ctx.actions, session: ctx.session).map { [$0] } ?? []
        case .delete:
            [makeItem(entry, title: String(localized: "Delete"), symbol: CardMenuSymbols.delete, ctx: ctx) {
                ctx.actions.delete?(item)
            }]
        default:
            buildOrganizeItems(entry, ctx: ctx)
        }
    }

    private func buildUseItems(_ entry: CardMenuEntry, ctx: MenuBuildContext) -> [NSMenuItem] {
        switch entry {
        case .paste:
            buildPastePair(ctx: ctx)
        case .pastePlain:
            [makeItem(
                entry,
                title: String(localized: "Paste as Plain Text"),
                symbol: TextTransform.stripFormatting.symbolName,
                ctx: ctx
            ) { ctx.actions.pasteAs?(item, .stripFormatting) }]
        case .copy:
            buildCopyPair(ctx: ctx)
        case .pasteAll:
            [makeItem(entry, title: String(localized: "Paste All"), symbol: CardMenuSymbols.pasteAll, ctx: ctx) {
                ctx.actions.pasteAll?()
            }]
        case .pasteOneByOne:
            [makeItem(
                entry,
                title: String(localized: "Paste One by One"),
                symbol: CardMenuSymbols.pasteOneByOne,
                ctx: ctx
            ) { ctx.actions.pasteOneByOne?() }]
        case .pasteAs:
            buildPasteAsItem(actions: ctx.actions, session: ctx.session).map { [$0] } ?? []
        case .copyAs:
            buildCopyAsItem(actions: ctx.actions, session: ctx.session).map { [$0] } ?? []
        default:
            []
        }
    }

    private func buildPastePair(ctx: MenuBuildContext) -> [NSMenuItem] {
        let pasteItem = makeItem(.paste, title: String(localized: "Paste"), symbol: CardMenuSymbols.paste, ctx: ctx) {
            ctx.actions.paste?(item)
        }
        // Non-intercepting visual Return glyph (UX-7): bare Return keyEquivalent would hijack Copy/Delete in NSMenu.
        pasteItem.badge = NSMenuItemBadge(string: "\u{21A9}")
        var items = [pasteItem]
        if CardMenuModel.alternate(of: .paste, in: ctx.facts) == .pasteAsFile,
           let pasteAsFile = ctx.actions.pasteAsFile
        {
            items.append(ctx.session.item(
                title: String(localized: "Paste as File"),
                symbol: CardMenuSymbols.asFile,
                keyEquivalent: "",
                modifiers: [.option],
                isAlternate: true
            ) { pasteAsFile(item) })
        }
        return items
    }

    private func buildCopyPair(ctx: MenuBuildContext) -> [NSMenuItem] {
        var items = [makeItem(.copy, title: String(localized: "Copy"), symbol: CardMenuSymbols.copy, ctx: ctx) {
            ctx.actions.copy?(item)
        }]
        if CardMenuModel.alternate(of: .copy, in: ctx.facts) == .copyPlain,
           let copyTransformed = ctx.actions.copyTransformed
        {
            items.append(ctx.session.item(
                title: String(localized: "Copy as Plain Text"),
                symbol: TextTransform.stripFormatting.symbolName,
                keyEquivalent: "c",
                modifiers: [.command, .option],
                isAlternate: true
            ) { copyTransformed(item, .stripFormatting) })
        }
        return items
    }

    private func buildOpenItems(_ entry: CardMenuEntry, ctx: MenuBuildContext) -> [NSMenuItem] {
        switch entry {
        case .show:
            [makeItem(entry, title: String(localized: "Show"), symbol: CardMenuSymbols.show, ctx: ctx) { performShow()
            }]
        case .hideAgain:
            [makeItem(entry, title: String(localized: "Hide Again"), symbol: CardMenuSymbols.hideAgain, ctx: ctx) {
                performHide()
            }]
        case .quickLook:
            [makeItem(entry, title: String(localized: "Quick Look"), symbol: CardMenuSymbols.quickLook, ctx: ctx) {
                ctx.actions.quickLook?(item)
            }]
        case .openLink:
            buildOpenLinkItem(session: ctx.session).map { [$0] } ?? []
        case .showInFinder:
            buildShowInFinderItem(files: ctx.revealableFiles, session: ctx.session).map { [$0] } ?? []
        case .openWith:
            buildEntityItems(actions: ctx.actions, session: ctx.session)
        default:
            buildOpenSpecialItems(entry, ctx: ctx)
        }
    }

    private func buildOpenSpecialItems(_ entry: CardMenuEntry, ctx: MenuBuildContext) -> [NSMenuItem] {
        switch entry {
        case .saveImage:
            return buildSaveImagePair(ctx: ctx)
        case .decodeJWT:
            guard item.sensitivity == .jwt, concealment.allowsDecode else { return [] }
            return [ctx.session.item(title: String(localized: "Decode JWT"), symbol: CardMenuSymbols.decodeJWT) {
                decodeJWT()
            }]
        case .barcode:
            return buildBarcodeItems(actions: ctx.actions, in: ctx.menu, session: ctx.session)
        case .aiActions:
            return buildAIActionItems(actions: ctx.actions, session: ctx.session)
        case .share:
            guard !ctx.facts.isCovered, !ctx.facts.isConcealed, !ctx.facts.isHiddenSecret, !ctx.facts.isPending,
                  let share = ctx.actions.share else { return [] }
            return [ctx.session.item(title: String(localized: "Share\u{2026}"), symbol: CardMenuSymbols.share) {
                share(item, ctx.anchorView)
            }]
        default:
            return []
        }
    }

    private func buildSaveImagePair(ctx: MenuBuildContext) -> [NSMenuItem] {
        var items = [makeItem(
            .saveImage,
            title: String(localized: "Save Image"),
            symbol: CardMenuSymbols.saveImage,
            ctx: ctx
        ) { ctx.actions.saveImage?(item) }]
        if CardMenuModel.alternate(of: .saveImage, in: ctx.facts) == .saveImageAs,
           let saveImageAs = ctx.actions.saveImageAs
        {
            items.append(ctx.session.item(
                title: String(localized: "Save Image As\u{2026}"),
                symbol: CardMenuSymbols.saveImage,
                keyEquivalent: "s",
                modifiers: [.command, .option],
                isAlternate: true
            ) { saveImageAs(item) })
        }
        return items
    }

    private func buildOrganizeItems(_ entry: CardMenuEntry, ctx: MenuBuildContext) -> [NSMenuItem] {
        switch entry {
        case .selectClips:
            guard let toggleSelection = ctx.actions.toggleSelection else { return [] }
            return [ctx.session.item(
                title: isSelected ? String(localized: "Deselect") : String(localized: "Select"),
                symbol: isSelected ? "checkmark.circle.fill" : "checkmark.circle"
            ) { toggleSelection(item) }]
        case .pin:
            let pins = ctx.actions.willPin?(item) ?? !item.isPinned
            return [ctx.session.item(
                title: pins ? String(localized: "Pin") : String(localized: "Unpin"),
                symbol: pins ? CardMenuSymbols.pin : CardMenuSymbols.unpin
            ) { ctx.actions.togglePin?(item) }]
        case .moveToCollection:
            return [buildMoveToCollectionItem(actions: ctx.actions, session: ctx.session)]
        case .mark:
            guard let setMark = ctx.actions.setMark else { return [] }
            return [buildMarkItem(
                setMark,
                actions: ctx.actions,
                accessibleSubmenu: ctx.accessibleColor,
                session: ctx.session
            )]
        case .rename:
            return [ctx.session.item(
                title: item.customTitle == nil ? String(localized: "Add Title") : String(localized: "Rename"),
                symbol: CardMenuSymbols.rename
            ) { beginRenamingTitle() }]
        case .showDetails:
            return buildShowDetailsPair(ctx: ctx)
        case .pasteShortcut:
            return [buildPasteShortcutItem(actions: ctx.actions, session: ctx.session)]
        case .setExpiry:
            return [buildExpiryItem(actions: ctx.actions, session: ctx.session)]
        default:
            return []
        }
    }

    private func buildShowDetailsPair(ctx: MenuBuildContext) -> [NSMenuItem] {
        if CardMenuModel.textEditable(ctx.facts), let editText = ctx.actions.editText {
            return [makeItem(
                .showDetails,
                title: String(localized: "Edit"),
                symbol: CardMenuSymbols.edit,
                ctx: ctx
            ) { editText(item) }]
        }
        guard let showDetails = ctx.actions.showDetails else { return [] }
        return [makeItem(
            .showDetails,
            title: String(localized: "Show Details"),
            symbol: CardMenuSymbols.showDetails,
            ctx: ctx
        ) { showDetails(item) }]
    }
}
