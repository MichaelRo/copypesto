// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

struct CardMenu: View {
    let card: ClipCard

    var body: some View {
        let item = card.item
        let concealment = card.concealment
        Button("Delete", systemImage: "trash", role: .destructive) { card.delete() }

        // Group 1: primary clip actions
        Button("Copy", systemImage: "doc.on.doc") { card.copy() }
        Button("Select Clips", systemImage: "checkmark.circle") {
            card.library.beginSelection(with: item.id)
        }
        if Self.canPreview(item: item, isConcealed: concealment.isConcealed) {
            Button("Preview", systemImage: "eye") { card.library.preview(item.id) }
        }
        if !concealment.isConcealed {
            Button("Share", systemImage: "square.and.arrow.up") { card.share() }
        }
        if !concealment.isConcealed, item.type == .url,
           case let .openInBrowser(url) = LinkOpenPolicy.action(for: item.displayPreviewText)
        {
            Button("Open Link", systemImage: "safari") { card.appState.openExternally(url) }
        }
        BarcodeActionsMenu(item: item, isConcealed: concealment.isConcealed)

        Divider()

        // Group 2: formats, AI, and content editing
        CopyActionsMenu(item: item)
        if !concealment.isConcealed, item.type == .url, item.sensitivityRaw == nil {
            let pageTitle = item.ogTitle?.trimmingCharacters(in: .whitespacesAndNewlines)
            let hasTitle = pageTitle?.isEmpty == false
            let hasPreview = card.media.linkPicture != nil
            if hasTitle || hasPreview {
                Menu("Link Preview", systemImage: "link") {
                    if let pageTitle, !pageTitle.isEmpty {
                        Button("Copy Page Title", systemImage: "text.quote") {
                            if card.appState.copyPageTitle(item) { card.library.didCopy(item.id) }
                        }
                    }
                    if card.media.linkPicture != nil {
                        Button("Copy Preview Image", systemImage: "photo") {
                            if card.appState.copyLinkPreviewImage(item) { card.library.didCopy(item.id) }
                        }
                    }
                }
            }
        }
        AIActionsMenu(item: item)
        if card.appState.canEditText(item), !card.appState.canEditSnippet(item) {
            Button("Edit Text\u{2026}", systemImage: "pencil") {
                Task {
                    let id = item.id
                    let revision = item.contentHash
                    guard let text = await loadPlainText(item), !card.appState.isHistoryLockedNow(),
                          let current = card.appState.historyStore?.item(for: id),
                          current.contentHash == revision, card.appState.canEditText(current) else { return }
                    card.library.open(id)
                    card.library.beginTextEdit(of: id, text: text, revision: revision)
                }
            }
        }

        Divider()

        // Group 3: organize, snippets, details, and selection
        Button(item.isPinned ? "Unpin" : "Pin", systemImage: item.isPinned ? "pin.slash" : "pin") { card.togglePin() }
        AddToCollectionMenu(item: item, collections: card.collections)
        MarkMenu(item: item)
        Button("Edit Details", systemImage: "info.circle") { card.library.open(item.id) }
        if card.appState.canEditSnippet(item) {
            Button("Edit Snippet\u{2026}", systemImage: "curlybraces") {
                Task {
                    guard let text = await loadPlainText(item) else { return }
                    card.library.beginSnippetEdit(of: item, text: text)
                }
            }
        }
        if card.appState.canMakeSnippet(item) {
            Button("Make Snippet\u{2026}", systemImage: "text.badge.plus") {
                Task {
                    guard let text = await loadPlainText(item) else { return }
                    card.library.beginMakeSnippet(of: item, text: text)
                }
            }
        }

        // Group 4: privacy
        if card.isCoveredForPrivacy
            || (concealment.isNSFWBlurred && !card.isCoveredForPrivacy)
            || item.sensitivityRaw != nil && concealment.isConcealed && card.appState.secretReveal.canAuthenticate
        {
            Divider()
            Button("Show", systemImage: "eye") { card.show() }
        } else if (item.sensitivityRaw != nil && card.appState.secretReveal.isShown(item.id))
            || (item.isNSFW && card.appState.secretReveal.isNSFWShown(item.id))
        {
            Divider()
            Button("Hide", systemImage: "eye.slash") { card.hide() }
        }
        if !concealment.isConcealed, item.sensitivityRaw == nil, item.type == .image || item.type == .url {
            Button(
                item.isNSFW ? "Mark as Not Sensitive" : "Mark as Sensitive",
                systemImage: item.isNSFW ? "eye" : "eye.slash"
            ) {
                card.appState.secretReveal.hideNSFW(item.id)
                card.appState.toggleSensitive(item)
            }
        }
        if !card.isCoveredForPrivacy, let choice = SecretChoice.offered(for: item) {
            secretChoiceButton(choice, item: item)
        }
    }

    /// Treat as Secret on an unmasked text, Not a Secret on one the scan's heuristics or the person hid (ADR 0090).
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

    static func canPreview(item: ClipboardItem, isConcealed: Bool) -> Bool {
        item.sensitivityRaw == nil && !isConcealed
    }

    private func loadPlainText(_ item: ClipboardItem) async -> String? {
        if let container = card.appState.historyContainer {
            return await ClipContent.load(itemID: item.id, container: container)?.plainText
        }
        return ClipContent.of(item)?.plainText
    }
}

struct AddToCollectionMenu: View {
    let item: ClipboardItem
    let collections: [Pinboard]
    @Environment(MobileAppState.self) private var appState

    var body: some View {
        let plain = collections.filter { !$0.isSmart }
        Menu("Add to Collection", systemImage: "folder.badge.plus") {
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
        }
        .disabled(plain.isEmpty)
    }
}

/// Six colors with their own dots and a check on the clip's own; choosing it again, or Remove Mark, takes it off.
struct MarkMenu: View {
    let item: ClipboardItem
    @Environment(MobileAppState.self) private var appState

    var body: some View {
        Menu("Mark", systemImage: "circle.fill") {
            ForEach(ClipMark.allCases, id: \.rawValue) { mark in
                Button {
                    appState.setMark(ClipMark.choosing(mark, over: [item.mark]), on: [item])
                } label: {
                    Label {
                        Text(mark.name ?? mark.rawValue)
                    } icon: {
                        Image(uiImage: Self.dot(mark, isCurrent: item.mark == mark))
                    }
                }
            }
            if item.mark != nil {
                Divider()
                Button("Remove Mark") { appState.setMark(nil, on: [item]) }
            }
        }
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
