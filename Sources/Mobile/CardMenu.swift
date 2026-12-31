// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI
import UIKit

struct CardMenu: View {
    let card: ClipCard

    /// What this clip's menu offers: the facts `CardMenuModel` orders (ADR 0015's menu order, shared with the Mac).
    private var facts: CardMenuFacts {
        let item = card.item
        let offer = card.appState.copyOffer(for: item)
        var facts = CardMenuFacts(platform: .iOS, type: item.type)
        facts.isCovered = card.isCoveredForPrivacy
        facts.isConcealed = card.concealment.isConcealed
        facts.isHiddenSecret = item.sensitivityRaw != nil
        facts.isPending = item.analysisPending
        facts.hasOpenableLink = item.type == .url
            && { if case .openInBrowser = LinkOpenPolicy.action(for: item.displayPreviewText) { true } else { false }
            }()
        facts.canEditText = card.appState.canEditText(item)
        facts.secretChoice = card.isCoveredForPrivacy ? nil : SecretChoice.offered(for: item).flatMap {
            $0 == .notASecret && !card.appState.secretReveal.canAuthenticate ? nil : $0
        }
        facts.coverAppName = card.isCoveredForPrivacy ? nil : card.appState.storageService?.learnedRules.coverAppOffer(
            bundleID: item.sourceBundleID, appName: item.sourceAppName, isRemote: item.isRemote
        )
        facts.reveal = reveal
        if !(offer.offersSaveToPhotos) { facts.unavailable.insert(.saveToPhotos) }
        if item.type == .file { facts.unavailable.insert(.share) }
        if !offer.offersDecodeJWT { facts.unavailable.insert(.decodeJWT) }
        if !card.appState.canSetTimedExpiry(of: item) { facts.unavailable.insert(.setExpiry) }
        if !Self.benefitsFromPreview(item: item) { facts.unavailable.insert(.preview) }
        if card.appState.aiOffer(for: item).isEmpty { facts.unavailable.insert(.aiActions) }
        if offer.structured.isEmpty, offer.transforms.isEmpty, offer.colorFormats.isEmpty,
           !offer.offersRecognizedText, !hasLinkParts
        {
            facts.unavailable.insert(.copyAs)
        }
        facts.hasRecognizedText = offer.offersRecognizedText
        facts.hasLinkPreview = hasLinkParts
        facts.hasEntityActions = !actionableEntities.isEmpty
        return facts
    }

    private var actionableEntities: [EntityDetector.Entity] {
        guard !card.isCoveredForPrivacy, !card.concealment.isConcealed,
              card.item.sensitivityRaw == nil, !card.item.analysisPending,
              card.item.type == .text || card.item.type == .code else { return [] }
        return Array(EntityDetector.detect(in: card.item.gridPreview).filter { $0.actionURL != nil }.prefix(4))
    }

    private var pageTitle: String? {
        let title = card.item.ogTitle?.trimmingCharacters(in: .whitespacesAndNewlines)
        return title?.isEmpty == false ? title : nil
    }

    private var hasLinkParts: Bool {
        card.item.type == .url && card.item.sensitivityRaw == nil && !card.concealment.isConcealed
            && (pageTitle != nil || card.media.linkPicture != nil)
    }

    private var reveal: CardMenuFacts.Reveal {
        let item = card.item
        let canShow = card.isCoveredForPrivacy
            || (card.concealment.isNSFWBlurred && !card.isCoveredForPrivacy)
            ||
            (item.sensitivityRaw != nil && card.concealment.isConcealed && card.appState.secretReveal
                .canAuthenticate)
        if canShow { return .canShow }
        let canHide = (item.sensitivityRaw != nil && card.appState.secretReveal.isShown(item.id))
            || (item.isNSFW && card.appState.secretReveal.isNSFWShown(item.id))
        return canHide ? .canHide : .none
    }

    var body: some View {
        let facts = facts
        let layout = CardMenuModel.layout(for: facts)
        topRow(layout.topRow)
        ForEach(Array(layout.groups.enumerated()), id: \.offset) { index, group in
            if index > 0 { Divider() }
            ForEach(group, id: \.self) { entry in
                row(entry, facts: facts)
            }
        }
    }

    /// Copy, Share (Show on a hidden clip), Pin and Delete, one row of buttons above the menu, as Mail draws it. Delete
    /// is red and asks as it always did. Not `.palette`: a palette keeps the menu open after a tap, because it is meant
    /// for picking a state, so Copy and Pin left the menu up and the next tap only closed it.
    private func topRow(_ entries: [CardMenuEntry]) -> some View {
        ControlGroup {
            ForEach(entries, id: \.self) { entry in
                switch entry {
                case .copy:
                    Button("Copy", systemImage: "doc.on.doc") { card.copy() }
                case .share:
                    Button("Share", systemImage: "square.and.arrow.up") { card.share() }
                case .show:
                    Button("Show", systemImage: "eye") { card.show() }
                case .pin:
                    Button(
                        card.item.isPinned ? "Unpin" : "Pin",
                        systemImage: card.item.isPinned ? "pin.slash" : "pin"
                    ) { card.togglePin() }
                case .delete:
                    Button("Delete", systemImage: "trash", role: .destructive) { card.delete() }
                default:
                    EmptyView()
                }
            }
        }
    }

    @ViewBuilder
    private func row(_ entry: CardMenuEntry, facts: CardMenuFacts) -> some View {
        switch entry {
        case .preview, .openLink, .openWith, .barcode, .copyAs, .decodeJWT, .aiActions, .saveToPhotos:
            openRow(entry)
        case .privacy:
            privacyMenu(facts)
        default:
            organizeRow(entry, facts: facts)
        }
    }

    @ViewBuilder
    private func openRow(_ entry: CardMenuEntry) -> some View {
        let item = card.item
        switch entry {
        case .preview:
            Button("Preview", systemImage: "eye") {
                let id = item.id
                card.library.presentAfterMenu { card.library.preview(id) }
            }
        case .openLink:
            if case let .openInBrowser(url) = LinkOpenPolicy.action(for: item.displayPreviewText) {
                Button("Open Link", systemImage: "safari") {
                    if !card.appState.isHistoryLockedNow(), card.appState.canUseBeforeExpiry(item) {
                        card.appState.openExternally(url)
                    }
                }
            }
        case .openWith:
            entityActionsMenu(item: item)
        case .barcode:
            BarcodeActionsMenu(item: item, isConcealed: card.concealment.isConcealed)
        case .copyAs:
            CopyActionsMenu(
                item: item, part: .copyAs, pageTitle: pageTitle, hasLinkPicture: card.media.linkPicture != nil
            )
        case .decodeJWT:
            CopyActionsMenu(item: item, part: .decodeJWT)
        case .aiActions:
            AIActionsMenu(item: item)
        default:
            Button("Save to Photos", systemImage: "square.and.arrow.down") {
                Task { await card.appState.saveToPhotos(item) }
            }
        }
    }

    @ViewBuilder
    private func organizeRow(_ entry: CardMenuEntry, facts: CardMenuFacts) -> some View {
        let item = card.item
        switch entry {
        case .moveToCollection:
            AddToCollectionMenu(
                item: item,
                collections: card.appState.historyStore?.pinboards ?? card.collections
            )
        case .mark:
            MarkMenu(item: item)
        case .rename:
            Button(
                CardTitles.clean(item.customTitle) == nil ? "Add Title" : "Rename",
                systemImage: "pencil.line"
            ) {
                let id = item.id
                let currentTitle = item.customTitle
                card.library.presentAfterMenu {
                    guard !card.appState.isHistoryLockedNow(),
                          !card.appState.secretReveal.isContentCovered else { return }
                    card.library.beginRenaming(id, currentTitle: currentTitle)
                }
            }
        case .showDetails:
            if CardMenuModel.textEditable(facts) {
                Button("Edit", systemImage: "pencil") {
                    let id = item.id
                    card.library.presentAfterMenu { card.library.openForTyping(id) }
                }
            } else {
                Button("Details", systemImage: "info.circle") {
                    let id = item.id
                    card.library.presentAfterMenu { card.library.open(id) }
                }
            }
        case .setExpiry:
            ClipExpiryMenu(item: item)
        case .selectClips:
            Button("Select Clips", systemImage: "checkmark.circle") { card.library.beginSelection(with: item.id) }
        default:
            EmptyView()
        }
    }

    @ViewBuilder
    private func privacyMenu(_ facts: CardMenuFacts) -> some View {
        let entries = CardMenuModel.privacyEntries(facts)
        if entries == [.hideAgain] {
            privacyEntryRow(.hideAgain, facts: facts)
                .accessibilityIdentifier(MobileAccessibilityID.privacyMenu)
        } else {
            Menu("Privacy", systemImage: "hand.raised") {
                ForEach(entries, id: \.self) { entry in
                    privacyEntryRow(entry, facts: facts)
                }
            }
            .accessibilityIdentifier(MobileAccessibilityID.privacyMenu)
        }
    }

    @ViewBuilder
    private func privacyEntryRow(_ entry: CardPrivacyEntry, facts: CardMenuFacts) -> some View {
        let item = card.item
        switch entry {
        case .markSensitive:
            let covered = item.isCoveredByContentFilter(in: NSFWMode.current())
            Button(
                covered ? "Mark as Not Sensitive" : "Mark as Sensitive",
                systemImage: covered ? "eye" : "eye.slash"
            ) {
                card.appState.secretReveal.hideNSFW(item.id)
                card.appState.toggleSensitive(item)
            }
        case .coverApp:
            if let name = facts.coverAppName {
                Button("Always Cover Clips from \(name)", systemImage: "eye.slash.circle") {
                    card.appState.secretReveal.hideNSFW(item.id)
                    card.appState.alwaysCoverClips(fromAppOf: item)
                }
            }
        case .secretChoice:
            if let choice = SecretChoice.offered(for: item) { secretChoiceButton(choice, item: item) }
        case .setExpiry:
            ClipExpiryMenu(item: item)
        case .hideAgain:
            Button("Hide Again", systemImage: "eye.slash") { card.hide() }
        }
    }

    /// Treat as Secret on an unmasked text, Not a Secret on one the scan's heuristics or the person hid (ADR 0003).
    @ViewBuilder
    private func secretChoiceButton(_ choice: SecretChoice, item: ClipboardItem) -> some View {
        switch choice {
        case .treatAsSecret:
            Button("Treat as Secret", systemImage: "lock") {
                Task { await card.appState.treatAsSecret(item) }
            }
        case .notASecret:
            if card.appState.secretReveal.canAuthenticate {
                Button("Not a Secret", systemImage: "lock.open") {
                    Task { await card.appState.showAsNotSecret(item) }
                }
            }
        }
    }

    @ViewBuilder
    private func entityActionsMenu(item: ClipboardItem) -> some View {
        let entities = actionableEntities
        if entities.count == 1, let entity = entities.first, let url = entity.actionURL {
            Button(entity.actionLabel, systemImage: entity.symbolName) {
                if !card.appState.isHistoryLockedNow(), card.appState.canUseBeforeExpiry(item) {
                    card.appState.openExternally(url)
                }
            }
        } else if entities.count > 1 {
            Menu("Open With", systemImage: "arrow.up.forward.app") {
                ForEach(Array(entities.enumerated()), id: \.offset) { _, entity in
                    if let url = entity.actionURL {
                        Button(entity.actionLabel, systemImage: entity.symbolName) {
                            if !card.appState.isHistoryLockedNow(), card.appState.canUseBeforeExpiry(item) {
                                card.appState.openExternally(url)
                            }
                        }
                    }
                }
            }
        }
    }

    static func canPreview(item: ClipboardItem, isConcealed: Bool) -> Bool {
        item.sensitivityRaw == nil && !isConcealed
    }

    /// Colors and short single-line clips already display 100% of their content inside `ClipCardMenuPreview`;
    /// full-screen Preview is reserved for pictures, files, and longer or multi-line clips.
    static func benefitsFromPreview(item: ClipboardItem) -> Bool {
        switch item.type {
        case .image, .file: true
        case .color: false
        case .text, .code, .url:
            item.cardText.count > 120 || item.cardText.filter(\.isNewline).count >= 3
        }
    }
}

struct AddToCollectionMenu: View {
    let item: ClipboardItem
    let collections: [Pinboard]
    /// The detail's chip names the collection the clip is in; elsewhere the menu says what it does.
    var namesCurrent = false
    @Environment(MobileAppState.self) private var appState
    @Environment(LibraryModel.self) private var library

    private var currentCollection: Pinboard? {
        guard namesCurrent, let id = item.collectionID else { return nil }
        return collections.first { $0.id == id }
    }

    var body: some View {
        let plain = CollectionTargets.accepting(collections)
        Menu {
            ForEach(plain, id: \.id) { board in
                Button {
                    appState.moveToCollection(item, collectionID: board.id)
                } label: {
                    if item.collectionID == board.id {
                        Label(board.name, systemImage: "checkmark")
                    } else {
                        Text(board.name)
                    }
                }
            }
            if item.collectionID != nil {
                Divider()
                Button("Remove from Collection") { appState.moveToCollection(item, collectionID: nil) }
            }
            if !plain.isEmpty || item.collectionID != nil { Divider() }
            Button("New Collection\u{2026}", systemImage: "plus") {
                let id = item.id
                library.presentAfterMenu { library.beginNewCollection(with: [id]) }
            }
            .accessibilityIdentifier(MobileAccessibilityID.newCollectionMenuItem)
        } label: {
            if let current = currentCollection {
                Label { Text(current.name) } icon: { CollectionIcon(symbol: current.symbolName) }
            } else {
                Label("Add to Collection", systemImage: "folder.badge.plus")
            }
        }
    }
}

/// Ten colors with their own dots and a check on the clip's own; choosing it again, or Remove Mark, takes it off.
struct MarkMenu: View {
    let item: ClipboardItem

    var body: some View {
        Menu("Color", systemImage: "circle.fill") { MarkMenuItems(item: item) }
    }

    /// A menu draws its icons as templates unless they are original images; a dynamic color follows the menu's
    /// appearance. The current mark is a filled circle with a check.
    static func dot(_ mark: ClipMark, isCurrent: Bool) -> UIImage {
        let color = UIColor { traits in
            let hex = ClipMarkStyle.hex(mark, dark: traits.userInterfaceStyle == .dark)
            guard let parsed = hex.flatMap(HexColorParser.parse) else { return .clear }
            return UIColor(
                red: CGFloat(parsed.red), green: CGFloat(parsed.green), blue: CGFloat(parsed.blue), alpha: 1
            )
        }
        let symbol = isCurrent ? "checkmark.circle.fill" : "circle.fill"
        return UIImage(systemName: symbol)?.withTintColor(color, renderingMode: .alwaysOriginal) ?? UIImage()
    }
}

/// The color menu's items, shared by the card menu's Color and the detail's Color chip.
struct MarkMenuItems: View {
    let item: ClipboardItem
    @Environment(MobileAppState.self) private var appState

    var body: some View {
        Group {
            ForEach(ClipMark.allCases, id: \.rawValue) { mark in
                Button {
                    appState.setMark(ClipMark.choosing(mark, over: [item.mark]), on: [item])
                } label: {
                    Label {
                        Text(mark.name ?? mark.rawValue)
                    } icon: {
                        Image(uiImage: MarkMenu.dot(mark, isCurrent: item.mark == mark))
                    }
                }
            }
            if item.mark != nil {
                Divider()
                Button("Remove Color") { appState.setMark(nil, on: [item]) }
            }
        }
    }
}
