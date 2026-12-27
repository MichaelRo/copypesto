// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import SwiftUI

// MARK: - The rows of the context menu that are more than one button

extension ClipboardCard {
    /// Whether the clip is hidden and can be shown, or shown and can be hidden again. One state, so Show and Hide
    /// Again are never both in the menu and only the one that is there takes ⌘E.
    var menuReveal: CardMenuFacts.Reveal {
        if let bulk = actions.bulkRevealPlan?(item) {
            if bulk.isEmpty { return .none }
            return bulk.willShow ? .canShow : .canHide
        }
        if isCoveredForPrivacy { return .canShow }
        if item.sensitivity != nil {
            guard canRevealHidden else { return .none }
            return revealedSecret == nil ? .canShow : .canHide
        }
        if isPrivacyBlurred { return .canHide }
        if isBlurredAsSensitive { return .canShow }
        if item.isCoveredByContentFilter(in: nsfwMode), isNSFWRevealed || revealedFromOutside { return .canHide }
        return .none
    }

    /// Every way to Show or Hide on a card ends here (its button, a cover's Show, the menu, VoiceOver), so each acts on
    /// the whole selection when the card is part of one.
    func performShow() {
        if actions.bulkRevealPlan?(item) != nil {
            actions.bulkSetRevealed?(item, true)
            return
        }
        if item.sensitivity != nil, !isCoveredForPrivacy { toggleReveal() } else { reveal() }
    }

    func performHide() {
        if actions.bulkRevealPlan?(item) != nil {
            actions.bulkSetRevealed?(item, false)
            return
        }
        if revealedSecret != nil { toggleReveal() } else { hideAgain() }
    }

    func toggleShown() {
        if revealedSecret != nil, !isCoveredForPrivacy {
            performHide()
        } else if hidesItsContent {
            performShow()
        }
    }

    var menuFacts: CardMenuFacts {
        var facts = CardMenuFacts(platform: .mac, type: item.type)
        facts.isCovered = isCoveredForPrivacy
        facts.isConcealed = concealment.isConcealed
        facts.isHiddenSecret = item.sensitivity != nil
        facts.reveal = menuReveal
        facts.isPending = item.analysisPending
        facts.canEditText = offersTextEdit
        facts.secretChoice = SecretChoice.offered(for: item)
        facts.coverAppName = actions.alwaysCoverApp == nil ? nil : actions.coverAppOffer?(item)
        facts.hasPasteSplit = actions.pasteSplit != nil && !StackSplit.offered(for: item).isEmpty
        facts.hasRecognizedText = item.type == .image && actions.copyRecognizedText != nil
            && actions.recognizedTextOffered?(item) == true
        facts.hasLinkPreview = item.type == .url && hasLinkPreviewParts
        facts.hasOpenableLink = item.type == .url && LinkOpener.title(for: LinkOpenPolicy.action(
            for: item.displayPreviewText
        )) != nil
        facts.hasRevealableFile = item.type == .file && concealment.allowsQuickLook && !revealableFiles.isEmpty
        facts.hasEntityActions = actions.entityAction != nil
        facts.unavailable = unavailableMenuEntries
        let targets = menuTargets
        if targets.count > 1 {
            facts.selectionCount = targets.count
            facts.selectionIsText = GridView.canJoin(targets)
            facts.selectionCanBeMarked = actions.sensitivityPlan?(item).targets.isEmpty == false
            facts.selectionCanBeSecret = actions.canTreatAsSecret?(item) == true
        }
        return facts
    }

    private var menuTargets: [ClipboardItem] {
        actions.menuTargets?(item) ?? [item]
    }

    private var hasLinkPreviewParts: Bool {
        (item.ogTitle.map { !$0.isEmpty } ?? false) || urlOGImage != nil || (item.ogImageThumbnail?.isEmpty == false)
    }

    private var revealableFiles: [URL] {
        FileClip.revealable(inText: item.displayPreviewText) { FileManager.default.fileExists(atPath: $0.path) }
    }

    /// What this host cannot do (a copy-only floating window has no paste; a preview has no actions at all).
    private var unavailableMenuEntries: Set<CardMenuEntry> {
        var gone: Set<CardMenuEntry> = []
        func drop(_ entry: CardMenuEntry, if missing: Bool) {
            if missing { gone.insert(entry) }
        }
        drop(.paste, if: actions.paste == nil)
        drop(.pasteAll, if: actions.pasteAll == nil)
        drop(.pasteOneByOne, if: actions.pasteOneByOne == nil)
        drop(.pastePlain, if: actions.pasteAs == nil)
        drop(.pasteAs, if: actions.pasteAs == nil && actions.pasteSplit == nil && actions.pasteAsFile == nil)
        drop(.copyAs, if: actions.copyTransformed == nil && actions.copyAsFile == nil && actions.copyText == nil)
        drop(.quickLook, if: actions.quickLook == nil)
        drop(.saveImage, if: actions.saveImage == nil)
        drop(
            .barcode,
            if: actions.barcodesAllowed == nil || actions.imageBytesForBarcodes == nil || actions.copyText == nil
        )
        drop(.decodeJWT, if: item.sensitivity != .jwt || actions.decodeJWT == nil || !concealment.allowsDecode)
        drop(.aiActions, if: AIAction.actions(for: item.type).isEmpty || actions.aiAction == nil)
        drop(.pin, if: actions.togglePin == nil)
        drop(.moveToCollection, if: actions.moveToCollection == nil)
        drop(.mark, if: actions.setMark == nil)
        drop(.editText, if: actions.editText == nil)
        drop(.showDetails, if: actions.showDetails == nil)
        drop(.pasteShortcut, if: actions.assignHotkey == nil)
        drop(.setExpiry, if: actions.setExpiry == nil)
        drop(
            .privacy,
            if: actions.toggleSensitive == nil && actions.treatAsSecret == nil && actions.notASecret == nil
                && actions.alwaysCoverApp == nil
        )
        return gone
    }

    // MARK: Paste As and Copy As

    @ViewBuilder
    var pasteAsMenu: some View {
        let transforms = TextTransform.available(for: item.type).filter { $0 != .stripFormatting }
        let structured = concealment.isConcealed ? [] : (actions.structuredTransforms?(item) ?? [])
        Menu {
            if !concealment.isConcealed {
                StructuredTransformRows(item: item, entries: structured, perform: actions.pasteAs)
            }
            TransformRows(transforms: transforms) { actions.pasteAs?(item, $0) }
            if let pasteSplit = actions.pasteSplit {
                ForEach(StackSplit.offered(for: item), id: \.self) { split in
                    Button { pasteSplit(item, split) } label: {
                        switch split {
                        case .lines: Label("Lines One by One", systemImage: "list.bullet")
                        case .cells: Label("Cells One by One", systemImage: "tablecells")
                        }
                    }
                }
            }
            if item.type != .file, !concealment.isConcealed, item.sensitivity == nil, !item.analysisPending,
               let pasteAsFile = actions.pasteAsFile
            {
                Button { pasteAsFile(item) } label: { Label("As File", systemImage: "doc") }
            }
        } label: {
            Label("Paste As\u{2026}", systemImage: "text.badge.chevron.right")
        }
    }

    @ViewBuilder
    var copyAsMenu: some View {
        let transforms = TextTransform.available(for: item.type)
        let structured = concealment.isConcealed ? [] : (actions.structuredTransforms?(item) ?? [])
        Menu {
            if item.type == .color, item.sensitivity == nil, let copyText = actions.copyText,
               let color = ColorLiteralParser.color(fromWholeString: item.displayPreviewText)
            {
                ForEach(ColorCopyFormat.allCases, id: \.self) { format in
                    Button(format.title) { copyText(item, format.string(for: color)) }
                }
            }
            if !concealment.isConcealed {
                StructuredTransformRows(item: item, entries: structured, perform: actions.copyTransformed)
            }
            TransformRows(transforms: transforms) { actions.copyTransformed?(item, $0) }
            copyAsExtras
        } label: {
            Label("Copy As\u{2026}", systemImage: "doc.on.doc.badge.gearshape")
        }
    }

    @ViewBuilder
    private var copyAsExtras: some View {
        if item.type == .image, let copy = actions.copyRecognizedText, actions.recognizedTextOffered?(item) == true {
            Button { _ = copy(item) } label: { Label("Recognized Text", systemImage: "text.viewfinder") }
        }
        if item.type == .url, item.sensitivity == nil, !concealment.isConcealed {
            if let pageTitle = item.ogTitle, !pageTitle.isEmpty, let copyText = actions.copyText {
                Button { copyText(item, pageTitle) } label: { Label("Page Title", systemImage: "text.quote") }
            }
            if let image = urlOGImage, let copyImage = actions.copyImage {
                Button { copyImage(item, image) } label: { Label("Preview Image", systemImage: "photo") }
            } else if let thumbData = item.ogImageThumbnail, !thumbData.isEmpty,
                      let copyImageData = actions.copyImageData
            {
                Button { copyImageData(item, thumbData) } label: { Label("Preview Image", systemImage: "photo") }
            }
        }
        if item.type != .file, item.sensitivity == nil, !concealment.isConcealed, !item.analysisPending,
           let copyAsFile = actions.copyAsFile
        {
            Button { copyAsFile(item) } label: { Label("As File", systemImage: "doc") }
        }
    }

    // MARK: Open

    @ViewBuilder
    var openLinkRow: some View {
        let link = LinkOpenPolicy.action(for: item.displayPreviewText)
        if let title = LinkOpener.title(for: link) {
            Button { LinkOpener.perform(link) } label: { Label(title, systemImage: LinkOpener.symbol(for: link)) }
        }
    }

    @ViewBuilder
    var showInFinderRow: some View {
        let files = revealableFiles
        if !files.isEmpty {
            Button { NSWorkspace.shared.activateFileViewerSelecting(files) } label: {
                Label("Show in Finder", systemImage: "folder")
            }
        }
    }

    @ViewBuilder
    var barcodeRow: some View {
        if let loadImageData = actions.imageBytesForBarcodes, let copyText = actions.copyText {
            BarcodeMenuSection(
                item: item,
                isAllowed: !isCoveredForPrivacy && (actions.barcodesAllowed?(item) ?? false),
                loadImageData: { loadImageData(item) },
                openURL: actions.openURL,
                copyText: copyText,
                copySecretText: actions.copySecretText
            )
        }
    }

    // MARK: Organize

    var pinRow: some View {
        let pins = actions.willPin?(item) ?? !item.isPinned
        return Button { actions.togglePin?(item) } label: {
            Label(pins ? "Pin" : "Unpin", systemImage: pins ? "pin" : "pin.slash")
        }
    }

    /// The collections a clip can be filed in (never a smart one), then New Collection… last.
    var moveMenu: some View {
        let targets = availableCollections.filter { CollectionTargets.accepts(isSmart: $0.isSmart) }
        let filedIn = Set(menuTargets.map(\.collectionID))
        return Menu {
            if filedIn != [nil] {
                Button { actions.moveToCollection?(item, nil) } label: {
                    Label("All (Remove from Collection)", systemImage: "tray.full")
                }
                Divider()
            }
            ForEach(targets, id: \.id) { collection in
                Button { actions.moveToCollection?(item, collection.id) } label: {
                    Label { Text(collection.name) } icon: { CollectionIcon(symbolName: collection.symbolName) }
                }
                .disabled(filedIn == [collection.id])
            }
            if !targets.isEmpty { Divider() }
            if let newCollection = actions.newCollection {
                Button { newCollection(item) } label: { Label("New Collection\u{2026}", systemImage: "plus") }
            }
        } label: {
            Label("Move to Collection", systemImage: "folder")
        }
    }

    var pasteShortcutMenu: some View {
        Menu {
            ForEach(1...9, id: \.self) { slot in
                let taken = unavailableHotkeySlots.contains(slot)
                let current = item.pinnedHotkeyIndex == slot
                Button { actions.assignHotkey?(item, slot) } label: {
                    Label(
                        "\u{2303}\(slot)\(current ? "  \u{2713}" : taken ? "  (taken)" : "")",
                        systemImage: taken ? "keyboard.badge.ellipsis" : "keyboard"
                    )
                }
                .disabled(taken || current)
            }
            if item.pinnedHotkeyIndex != nil {
                Divider()
                Button(role: .destructive) { actions.assignHotkey?(item, nil) } label: {
                    Label("Remove Shortcut", systemImage: "keyboard.badge.minus")
                }
            }
        } label: {
            Label("Paste Shortcut", systemImage: "keyboard")
        }
    }

    var expiryMenu: some View {
        Menu {
            Button { actions.setExpiry?(item, .distantPast) } label: {
                Label("Burn After Paste", systemImage: "flame")
            }
            Button { actions.setExpiry?(item, .now + 3600) } label: { Label("Expire in 1 Hour", systemImage: "clock") }
            Button { actions.setExpiry?(item, .now + 86_400) } label: {
                Label("Expire in 24 Hours", systemImage: "clock")
            }
            Button { actions.setExpiry?(item, .now + 7 * 86_400) } label: {
                Label("Expire in 1 Week", systemImage: "clock")
            }
            if menuTargets.contains(where: { $0.expiresAt != nil }) {
                Divider()
                Button(role: .destructive) { actions.setExpiry?(item, nil) } label: {
                    Label("Remove Expiry", systemImage: "clock.badge.xmark")
                }
            }
        } label: {
            Label("Set Expiry", systemImage: "clock")
        }
    }

    // MARK: Privacy

    func privacyMenu(_ facts: CardMenuFacts) -> some View {
        Menu {
            ForEach(CardMenuModel.privacyEntries(facts), id: \.self) { entry in
                switch entry {
                case .markSensitive:
                    if let plan = actions.sensitivityPlan?(item), !plan.targets.isEmpty,
                       let toggleSensitive = actions.toggleSensitive
                    {
                        Button {
                            hideAgain()
                            toggleSensitive(item)
                        } label: {
                            Label(
                                plan.makeSensitive ? "Mark as Sensitive" : "Mark as Not Sensitive",
                                systemImage: plan.makeSensitive ? "eye.slash" : "eye"
                            )
                        }
                    }
                case .coverApp:
                    if let name = facts.coverAppName, let alwaysCoverApp = actions.alwaysCoverApp {
                        Button {
                            hideAgain()
                            alwaysCoverApp(item)
                        } label: {
                            Label("Always Cover Clips from \(name)", systemImage: "eye.slash.circle")
                        }
                    }
                case .secretChoice:
                    if facts.selectionCount > 1 {
                        secretChoiceButton(.treatAsSecret)
                    } else if let choice = SecretChoice.offered(for: item) {
                        secretChoiceButton(choice)
                    }
                case .hideAgain:
                    Button { performHide() } label: { Label("Hide Again", systemImage: "eye.slash") }
                        .keyboardShortcut(CardMenuModel.hideAgainShortcut(in: facts).map(Self.keyboardShortcut))
                case .setExpiry:
                    EmptyView()
                }
            }
        } label: {
            Label("Privacy", systemImage: "hand.raised")
        }
    }
}
