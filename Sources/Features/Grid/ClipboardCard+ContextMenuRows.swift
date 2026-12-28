// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import SwiftUI

// MARK: - Native menu rows (Facts, Paste As, Copy As, Open)

extension ClipboardCard {
    /// Whether the clip is hidden and can be shown, or shown and can be hidden again. One state, so Show and Hide
    /// Again are never both in the menu and only the one that is there takes ⌘E.
    func menuReveal(using menuActions: CardActions) -> CardMenuFacts.Reveal {
        if let bulk = menuActions.bulkRevealPlan?(item) {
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

    func menuFacts(using menuActions: CardActions, revealableFiles: [URL]? = nil) -> CardMenuFacts {
        let files = revealableFiles ?? (item.type == .file ? computeRevealableFiles() : [])
        var facts = CardMenuFacts(platform: .mac, type: item.type)
        facts.isCovered = isCoveredForPrivacy
        facts.isConcealed = concealment.isConcealed
        facts.isHiddenSecret = item.sensitivityRaw != nil
        facts.reveal = menuReveal(using: menuActions)
        facts.isPending = item.analysisPending
        facts.canEditText = offersTextEdit
        facts.secretChoice = SecretChoice.offered(for: item)
        facts.coverAppName = menuActions.alwaysCoverApp == nil ? nil : menuActions.coverAppOffer?(item)
        facts.hasPasteSplit = menuActions.pasteSplit != nil && !StackSplit.offered(for: item).isEmpty
        facts.hasRecognizedText = item.type == .image && menuActions.copyRecognizedText != nil
            && menuActions.recognizedTextOffered?(item) == true
        facts.hasLinkPreview = item.type == .url && hasLinkPreviewParts
        facts.hasOpenableLink = item.type == .url && LinkOpener.title(for: LinkOpenPolicy.action(
            for: item.displayPreviewText
        )) != nil
        facts.hasRevealableFile = item.type == .file && concealment.allowsQuickLook && !files.isEmpty
        facts.hasEntityActions = menuActions.entityAction != nil
        facts.unavailable = unavailableMenuEntries(using: menuActions, revealableFiles: files)
        let targets = menuTargets(using: menuActions)
        if targets.count > 1 {
            facts.selectionCount = targets.count
            facts.selectionIsText = GridView.canJoin(targets)
            facts.selectionCanBeMarked = menuActions.sensitivityPlan?(item).targets.isEmpty == false
            facts.selectionCanBeSecret = menuActions.canTreatAsSecret?(item) == true
        }
        return facts
    }

    func menuTargets(using menuActions: CardActions) -> [ClipboardItem] {
        menuActions.menuTargets?(item) ?? [item]
    }

    private var hasLinkPreviewParts: Bool {
        (item.ogTitle.map { !$0.isEmpty } ?? false) || urlOGImage != nil || (item.ogImageThumbnail?.isEmpty == false)
    }

    func computeRevealableFiles() -> [URL] {
        FileClip.revealable(inText: item.displayPreviewText) { FileManager.default.fileExists(atPath: $0.path) }
    }

    /// What this host cannot do (a copy-only floating window has no paste; a preview has no actions at all).
    private func unavailableMenuEntries(
        using menuActions: CardActions,
        revealableFiles: [URL]
    )
    -> Set<CardMenuEntry> {
        var gone: Set<CardMenuEntry> = []
        func drop(_ entry: CardMenuEntry, if missing: Bool) {
            if missing { gone.insert(entry) }
        }
        drop(.paste, if: menuActions.paste == nil)
        drop(.pasteAll, if: menuActions.pasteAll == nil)
        drop(.pasteOneByOne, if: menuActions.pasteOneByOne == nil)
        drop(.pastePlain, if: menuActions.pasteAs == nil)
        drop(
            .pasteAs,
            if: menuActions.pasteAs == nil && menuActions.pasteSplit == nil
                && menuActions.pasteAsFile == nil
        )
        drop(
            .copyAs,
            if: menuActions.copyTransformed == nil && menuActions.copyAsFile == nil
                && menuActions.copyText == nil
        )
        drop(.quickLook, if: menuActions.quickLook == nil)
        drop(.saveImage, if: menuActions.saveImage == nil)
        drop(
            .barcode,
            if: menuActions.barcodesAllowed == nil || menuActions.imageBytesForBarcodes == nil
                || menuActions.copyText == nil
        )
        drop(.decodeJWT, if: item.sensitivity != .jwt || menuActions.decodeJWT == nil || !concealment.allowsDecode)
        drop(.aiActions, if: AIAction.actions(for: item.type).isEmpty || menuActions.aiAction == nil)
        drop(.share, if: menuActions.share == nil || (item.type == .file && revealableFiles.isEmpty))
        drop(.pin, if: menuActions.togglePin == nil)
        drop(.moveToCollection, if: menuActions.moveToCollection == nil)
        drop(.mark, if: menuActions.setMark == nil)
        drop(.editText, if: menuActions.editText == nil)
        drop(.showDetails, if: menuActions.showDetails == nil)
        drop(.pasteShortcut, if: menuActions.assignHotkey == nil)
        drop(.setExpiry, if: menuActions.setExpiry == nil)
        drop(
            .privacy,
            if: menuActions.toggleSensitive == nil && menuActions.treatAsSecret == nil && menuActions.notASecret == nil
                && menuActions.alwaysCoverApp == nil
        )
        return gone
    }

    // MARK: Paste As and Copy As

    func buildPasteAsItem(actions menuActions: CardActions, session: CardMenuSession) -> NSMenuItem? {
        let transforms = menuActions.pasteAs == nil
            ? [] : TextTransform.available(for: item.type).filter { $0 != .stripFormatting }
        let structured = concealment.isConcealed ? [] : (menuActions.structuredTransforms?(item) ?? [])
        let splits = menuActions.pasteSplit == nil ? [] : StackSplit.offered(for: item)
        let canPasteFile = item.type != .file && item.type != .color && !concealment.isConcealed
            && item.sensitivityRaw == nil && !item.analysisPending && menuActions.pasteAsFile != nil

        // Unwrap 1-item Paste As submenus (e.g. Image/Color with only "As File") directly to top-level.
        if structured.isEmpty, transforms.isEmpty, splits.isEmpty, canPasteFile,
           let pasteAsFile = menuActions.pasteAsFile
        {
            return session.item(title: String(localized: "Paste as File"), symbol: CardMenuSymbols.asFile) {
                pasteAsFile(item)
            }
        }

        let submenu = NSMenu(title: String(localized: "Paste As"))
        submenu.autoenablesItems = false
        let hasAfterStructured = !transforms.isEmpty || !splits.isEmpty || canPasteFile
        if !concealment.isConcealed {
            StructuredTransformRows(item: item, entries: structured, perform: menuActions.pasteAs)
                .append(to: submenu, via: session, addTrailingDivider: hasAfterStructured)
        }
        TransformRows(transforms: transforms) { menuActions.pasteAs?(item, $0) }.append(to: submenu, via: session)
        if let pasteSplit = menuActions.pasteSplit, !splits.isEmpty {
            if !submenu.items.isEmpty { submenu.addItem(.separator()) }
            for split in splits {
                let title = split == .lines
                    ? String(localized: "Lines One by One")
                    : String(localized: "Cells One by One")
                let symbol = split == .lines ? CardMenuSymbols.splitLines : CardMenuSymbols.splitCells
                submenu.addItem(session.item(title: title, symbol: symbol) { pasteSplit(item, split) })
            }
        }
        if canPasteFile, let pasteAsFile = menuActions.pasteAsFile {
            if !submenu.items.isEmpty { submenu.addItem(.separator()) }
            submenu.addItem(session.item(title: String(localized: "As File"), symbol: CardMenuSymbols.asFile) {
                pasteAsFile(item)
            })
        }
        guard !submenu.items.isEmpty else { return nil }
        return session.submenuItem(
            title: String(localized: "Paste As"),
            symbol: CardMenuSymbols.pasteAs,
            submenu: submenu
        )
    }

    func buildCopyAsItem(actions menuActions: CardActions, session: CardMenuSession) -> NSMenuItem? {
        let transforms = menuActions.copyTransformed == nil ? [] : TextTransform.available(for: item.type)
        let structured = concealment.isConcealed ? [] : (menuActions.structuredTransforms?(item) ?? [])
        let colorFormats: [ColorCopyFormat] = if item.type == .color, item.sensitivityRaw == nil,
                                                 menuActions.copyText != nil,
                                                 ColorLiteralParser.color(fromWholeString: item.displayPreviewText)
                                                 != nil
        {
            ColorCopyFormat.allCases
        } else {
            []
        }

        let extras = buildCopyAsExtras(actions: menuActions, session: session)
        // Unwrap 1-item Copy As submenus (e.g. Image with only "As File" or only "Recognized Text").
        if colorFormats.isEmpty, structured.isEmpty, transforms.isEmpty, extras.count == 1 {
            let single = extras[0]
            if single.title == String(localized: "As File") {
                single.title = String(localized: "Copy as File")
            } else if single.title == String(localized: "Recognized Text") {
                single.title = String(localized: "Copy Recognized Text")
            }
            return single
        }

        let submenu = NSMenu(title: String(localized: "Copy As"))
        submenu.autoenablesItems = false
        if !colorFormats.isEmpty, let copyText = menuActions.copyText,
           let color = ColorLiteralParser.color(fromWholeString: item.displayPreviewText)
        {
            for format in colorFormats {
                submenu.addItem(session.item(title: format.title) { copyText(item, format.string(for: color)) })
            }
        }
        let hasAfterStructured = !transforms.isEmpty || !extras.isEmpty
        if !concealment.isConcealed {
            StructuredTransformRows(item: item, entries: structured, perform: menuActions.copyTransformed)
                .append(to: submenu, via: session, addTrailingDivider: hasAfterStructured)
        }
        TransformRows(transforms: transforms) { menuActions.copyTransformed?(item, $0) }
            .append(to: submenu, via: session)
        if !extras.isEmpty {
            if !submenu.items.isEmpty { submenu.addItem(.separator()) }
            for extra in extras {
                submenu.addItem(extra)
            }
        }
        guard !submenu.items.isEmpty else { return nil }
        return session.submenuItem(
            title: String(localized: "Copy As"),
            symbol: CardMenuSymbols.copyAs,
            submenu: submenu
        )
    }

    private func buildCopyAsExtras(actions menuActions: CardActions, session: CardMenuSession) -> [NSMenuItem] {
        var extras: [NSMenuItem] = []
        if item.type == .image, let copy = menuActions.copyRecognizedText,
           menuActions.recognizedTextOffered?(item) == true
        {
            extras.append(session.item(
                title: String(localized: "Recognized Text"),
                symbol: CardMenuSymbols.textViewfinder
            ) { _ = copy(item) })
        }
        if item.type == .url, item.sensitivityRaw == nil, !concealment.isConcealed {
            if let pageTitle = item.ogTitle, !pageTitle.isEmpty, let copyText = menuActions.copyText {
                extras.append(session.item(title: String(localized: "Page Title"), symbol: CardMenuSymbols.pageTitle) {
                    copyText(item, pageTitle)
                })
            }
            if let image = urlOGImage, let copyImage = menuActions.copyImage {
                extras.append(session.item(
                    title: String(localized: "Preview Image"),
                    symbol: CardMenuSymbols.previewImage
                ) { copyImage(item, image) })
            } else if let thumbData = item.ogImageThumbnail, !thumbData.isEmpty,
                      let copyImageData = menuActions.copyImageData
            {
                extras.append(session.item(
                    title: String(localized: "Preview Image"),
                    symbol: CardMenuSymbols.previewImage
                ) { copyImageData(item, thumbData) })
            }
        }
        if item.type != .file, item.sensitivityRaw == nil, !concealment.isConcealed, !item.analysisPending,
           let copyAsFile = menuActions.copyAsFile
        {
            extras.append(session.item(title: String(localized: "As File"), symbol: CardMenuSymbols.asFile) {
                copyAsFile(item)
            })
        }
        return extras
    }

    // MARK: Open

    func buildOpenLinkItem(session: CardMenuSession) -> NSMenuItem? {
        let link = LinkOpenPolicy.action(for: item.displayPreviewText)
        guard let title = LinkOpener.title(for: link) else { return nil }
        return session.item(title: title, symbol: LinkOpener.symbol(for: link)) { LinkOpener.perform(link) }
    }

    func buildShowInFinderItem(files: [URL], session: CardMenuSession) -> NSMenuItem? {
        guard !files.isEmpty else { return nil }
        return session.item(title: String(localized: "Show in Finder"), symbol: CardMenuSymbols.showInFinder) {
            NSWorkspace.shared.activateFileViewerSelecting(files)
        }
    }

    /// Unwraps a single detected entity directly to top-level (M2); uses `Open With` submenu for 2+ entities.
    func buildEntityItems(actions menuActions: CardActions, session: CardMenuSession) -> [NSMenuItem] {
        guard let onEntityAction = menuActions.entityAction else { return [] }
        let entities = Array(EntityDetector.detect(in: item.gridPreview).prefix(4))
        guard !entities.isEmpty else { return [] }
        if entities.count == 1 {
            let entity = entities[0]
            return [session.item(title: entity.actionLabel, symbol: entity.symbolName) { onEntityAction(entity) }]
        }
        let submenu = NSMenu(title: String(localized: "Open With"))
        submenu.autoenablesItems = false
        for entity in entities {
            submenu.addItem(session.item(title: entity.actionLabel, symbol: entity.symbolName) {
                onEntityAction(entity)
            })
        }
        return [session.submenuItem(
            title: String(localized: "Open With"),
            symbol: CardMenuSymbols.openWith,
            submenu: submenu
        )]
    }

    /// Unwraps a 1-item AI Actions list (e.g. Image → `Describe Image`) directly to top-level (M2).
    func buildAIActionItems(actions menuActions: CardActions, session: CardMenuSession) -> [NSMenuItem] {
        guard let onAIAction = menuActions.aiAction else { return [] }
        let availability = AIAvailability.current
        guard availability.presentation != .hidden else { return [] }
        let aiList = AIAction.actions(for: item.type)
        guard !aiList.isEmpty else { return [] }
        let supportsVision = AppleIntelligenceClient.supportsVision

        if aiList.count == 1 {
            let action = aiList[0]
            let enabled = action.isEnabled(availability: availability, supportsVision: supportsVision)
            let title = enabled ? action.rawValue : "\(action.rawValue) (\(availability.message))"
            return [session.item(title: title, symbol: action.symbolName, isEnabled: enabled) {
                onAIAction(item, action)
            }]
        }

        let submenuTitle = availability.isAvailable
            ? String(localized: "AI Actions")
            : String(localized: "AI Actions (\(availability.message))")
        let submenu = NSMenu(title: submenuTitle)
        submenu.autoenablesItems = false
        for action in aiList {
            let enabled = action.isEnabled(availability: availability, supportsVision: supportsVision)
            submenu.addItem(session.item(title: action.rawValue, symbol: action.symbolName, isEnabled: enabled) {
                onAIAction(item, action)
            })
        }
        return [session.submenuItem(title: submenuTitle, symbol: CardMenuSymbols.aiActions, submenu: submenu)]
    }

    func buildBarcodeItems(
        actions menuActions: CardActions,
        in menu: NSMenu,
        session: CardMenuSession
    )
    -> [NSMenuItem] {
        guard !isCoveredForPrivacy,
              menuActions.barcodesAllowed?(item) == true,
              let loadImageData = menuActions.imageBytesForBarcodes,
              let copyText = menuActions.copyText else { return [] }

        if let cached = BarcodeDetector.cached(id: item.id, contentHash: item.contentHash) {
            return makeBarcodeMenuItems(
                payloads: cached,
                actions: menuActions,
                copyText: copyText,
                session: session
            )
        }

        let itemRef = item
        let coveredAtBuild = isCoveredForPrivacy
        let insertionAnchor = NSMenuItem.separator()
        insertionAnchor.isHidden = true
        session.onWillOpen { [weak menu, weak session] in
            guard let activeSession = session else { return }
            let task = Task { @MainActor [weak menu, weak activeSession] in
                guard let currentSession = activeSession, !Task.isCancelled, currentSession.isTracking,
                      !itemRef.isDeleted, !coveredAtBuild,
                      menuActions.barcodesAllowed?(itemRef) == true,
                      let data = loadImageData(itemRef) else { return }
                let detected = await BarcodeDetector.detect(
                    id: itemRef.id,
                    contentHash: itemRef.contentHash,
                    imageData: { data }
                )
                guard let menu, let currentSession = activeSession, !Task.isCancelled, currentSession.isTracking,
                      !itemRef.isDeleted, menuActions.barcodesAllowed?(itemRef) == true,
                      !detected.isEmpty else { return }
                let index = menu.index(of: insertionAnchor)
                guard index >= 0 else { return }
                let rows = makeBarcodeMenuItems(
                    payloads: detected,
                    actions: menuActions,
                    copyText: copyText,
                    session: currentSession
                )
                for (offset, row) in rows.enumerated() {
                    menu.insertItem(row, at: index + offset)
                }
            }
            activeSession.track(task)
        }
        return [insertionAnchor]
    }

    private func makeBarcodeMenuItems(
        payloads: [BarcodePayload],
        actions menuActions: CardActions,
        copyText: @escaping (ClipboardItem, String) -> Void,
        session: CardMenuSession
    )
    -> [NSMenuItem] {
        guard !payloads.isEmpty else { return [] }
        var rows: [NSMenuItem] = [
            NSMenuItem.sectionHeader(title: payloads.first?.kind.label ?? String(localized: "QR Code"))
        ]
        for payload in payloads.prefix(3) {
            if let url = payload.urlToOpen, let openURL = menuActions.openURL {
                rows.append(session.item(
                    title: String(localized: "Open Link from \(payload.kind.label)"),
                    symbol: CardMenuSymbols.qrLink
                ) { openURL(url) })
            }
            rows.append(session.item(title: payload.copyActionTitle, symbol: payload.kind.symbolName) {
                if payload.copiesAsSecret, let copySecretText = menuActions.copySecretText {
                    copySecretText(item, payload.copyableValue)
                } else {
                    copyText(item, payload.copyableValue)
                }
            })
            if let secondaryTitle = payload.secondaryCopyTitle,
               let secondaryValue = payload.secondaryCopyValue
            {
                rows.append(session.item(title: secondaryTitle, symbol: CardMenuSymbols.qrWifi) {
                    copyText(item, secondaryValue)
                })
            }
        }
        return rows
    }
}
