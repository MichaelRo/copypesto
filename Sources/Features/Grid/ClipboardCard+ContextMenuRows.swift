// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import SwiftData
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
        facts.offersSelect = menuActions.offersSelect?(item) == true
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
        FileClip.revealable(inText: item.displayPreviewText) { url in
            if url.path.hasPrefix("/Volumes/"),
               let local = (try? url.resourceValues(forKeys: [.volumeIsLocalKey]))?.volumeIsLocal,
               !local
            {
                return false
            }
            return FileManager.default.fileExists(atPath: url.path)
        }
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
        drop(.selectClips, if: menuActions.toggleSelection == nil)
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
        drop(.showDetails, if: menuActions.showDetails == nil && menuActions.editText == nil)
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
        let splits = menuActions.pasteSplit == nil ? [] : StackSplit.offered(for: item)
        let canPasteFile = item.type != .file && item.type != .color && !concealment.isConcealed
            && item.sensitivityRaw == nil && !item.analysisPending && menuActions.pasteAsFile != nil

        // Fast-path 1-item unwrap when no text transforms or splits apply (e.g. Image → "Paste as File"), avoiding
        // any structured payload scan on root menu open.
        if transforms.isEmpty, splits.isEmpty {
            let structured = concealment.isConcealed ? [] : (menuActions.structuredTransforms?(item) ?? [])
            if structured.isEmpty, canPasteFile, let pasteAsFile = menuActions.pasteAsFile {
                return session.item(title: String(localized: "Paste as File"), symbol: CardMenuSymbols.asFile) {
                    pasteAsFile(item)
                }
            }
            guard !structured.isEmpty || canPasteFile else { return nil }
        }

        let submenu = NSMenu(title: String(localized: "Paste As"))
        submenu.autoenablesItems = false
        let card = self
        session.registerLazySubmenu(submenu) { [weak session] target in
            guard let session else { return }
            card.populatePasteAsSubmenu(
                target,
                splits: splits,
                canPasteFile: canPasteFile,
                actions: menuActions,
                session: session
            )
        }
        return session.submenuItem(
            title: String(localized: "Paste As"),
            symbol: CardMenuSymbols.pasteAs,
            submenu: submenu
        )
    }

    private func populatePasteAsSubmenu(
        _ target: NSMenu,
        splits: [StackSplit],
        canPasteFile: Bool,
        actions menuActions: CardActions,
        session: CardMenuSession
    ) {
        guard !item.isDeleted, menuActions.allowsLiveMenuContent?(item) != false else { return }
        let transforms = menuActions.pasteAs == nil
            ? [] : TextTransform.available(for: item.type).filter { $0 != .stripFormatting }
        let structured = concealment.isConcealed ? [] : (menuActions.structuredTransforms?(item) ?? [])
        let hasAfterStructured = !transforms.isEmpty || !splits.isEmpty || canPasteFile
        if !concealment.isConcealed {
            StructuredTransformRows(item: item, entries: structured, perform: menuActions.pasteAs)
                .append(to: target, via: session, addTrailingDivider: hasAfterStructured)
        }
        TransformRows(transforms: transforms) { menuActions.pasteAs?(item, $0) }
            .append(to: target, via: session)
        if let pasteSplit = menuActions.pasteSplit, !splits.isEmpty {
            if !target.items.isEmpty { target.addItem(.separator()) }
            for split in splits {
                let title = split == .lines
                    ? String(localized: "Lines One by One")
                    : String(localized: "Cells One by One")
                let symbol = split == .lines ? CardMenuSymbols.splitLines : CardMenuSymbols.splitCells
                target.addItem(session.item(title: title, symbol: symbol) { pasteSplit(item, split) })
            }
        }
        if canPasteFile, let pasteAsFile = menuActions.pasteAsFile {
            if !target.items.isEmpty { target.addItem(.separator()) }
            target.addItem(session.item(title: String(localized: "As File"), symbol: CardMenuSymbols.asFile) {
                pasteAsFile(item)
            })
        }
    }

    func buildCopyAsItem(actions menuActions: CardActions, session: CardMenuSession) -> NSMenuItem? {
        let transforms = menuActions.copyTransformed == nil ? [] : TextTransform.available(for: item.type)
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
        // Fast-path 1-item unwrap (e.g. Image with only "As File" or only "Recognized Text") without scanning text.
        if colorFormats.isEmpty, transforms.isEmpty {
            let structured = concealment.isConcealed ? [] : (menuActions.structuredTransforms?(item) ?? [])
            if structured.isEmpty, extras.count == 1 {
                let single = extras[0]
                if single.title == String(localized: "As File") {
                    single.title = String(localized: "Copy as File")
                } else if single.title == String(localized: "Recognized Text") {
                    single.title = String(localized: "Copy Recognized Text")
                }
                return single
            }
            guard !structured.isEmpty || !extras.isEmpty else { return nil }
        }

        let submenu = NSMenu(title: String(localized: "Copy As"))
        submenu.autoenablesItems = false
        let card = self
        session.registerLazySubmenu(submenu) { [weak session] target in
            guard let session else { return }
            card.populateCopyAsSubmenu(
                target,
                colorFormats: colorFormats,
                extras: extras,
                actions: menuActions,
                session: session
            )
        }
        return session.submenuItem(
            title: String(localized: "Copy As"),
            symbol: CardMenuSymbols.copyAs,
            submenu: submenu
        )
    }

    private func populateCopyAsSubmenu(
        _ target: NSMenu,
        colorFormats: [ColorCopyFormat],
        extras: [NSMenuItem],
        actions menuActions: CardActions,
        session: CardMenuSession
    ) {
        guard !item.isDeleted, menuActions.allowsLiveMenuContent?(item) != false else { return }
        let transforms = menuActions.copyTransformed == nil ? [] : TextTransform.available(for: item.type)
        if !colorFormats.isEmpty, let copyText = menuActions.copyText,
           let color = ColorLiteralParser.color(fromWholeString: item.displayPreviewText)
        {
            for format in colorFormats {
                target.addItem(session.item(title: format.title) {
                    copyText(item, format.string(for: color))
                })
            }
        }
        let structured = concealment.isConcealed ? [] : (menuActions.structuredTransforms?(item) ?? [])
        let hasAfterStructured = !transforms.isEmpty || !extras.isEmpty
        if !concealment.isConcealed {
            StructuredTransformRows(item: item, entries: structured, perform: menuActions.copyTransformed)
                .append(to: target, via: session, addTrailingDivider: hasAfterStructured)
        }
        TransformRows(transforms: transforms) { menuActions.copyTransformed?(item, $0) }
            .append(to: target, via: session)
        if !extras.isEmpty {
            if !target.items.isEmpty { target.addItem(.separator()) }
            for extra in extras {
                target.addItem(extra)
            }
        }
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
        let capabilities = MenuAICapabilityCache.shared.current()
        let availability = capabilities.availability
        guard availability.presentation != .hidden else { return [] }
        let aiList = AIAction.actions(for: item.type)
        guard !aiList.isEmpty else { return [] }
        let supportsVision = capabilities.supportsVision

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
        let itemID = item.id
        let itemHash = item.contentHash
        let container = menuActions.barcodeContainer
        let coveredAtBuild = isCoveredForPrivacy
        let insertionAnchor = NSMenuItem.separator()
        insertionAnchor.isHidden = true
        session.onWillOpen { [weak menu, weak session] in
            guard let activeSession = session else { return }
            let task = Task { @MainActor [weak menu, weak activeSession] in
                guard let currentSession = activeSession, !Task.isCancelled, currentSession.isTracking,
                      !itemRef.isDeleted, !coveredAtBuild,
                      menuActions.barcodesAllowed?(itemRef) == true else { return }
                let detected: [BarcodePayload]
                if let container {
                    detected = await BarcodeDetector.detect(id: itemID, contentHash: itemHash) {
                        Self.decryptImageBytesOffMain(itemID: itemID, in: container)
                    }
                } else {
                    guard let data = loadImageData(itemRef) else { return }
                    detected = await BarcodeDetector.detect(
                        id: itemID,
                        contentHash: itemHash,
                        imageData: { data }
                    )
                }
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

    private nonisolated static func decryptImageBytesOffMain(itemID: UUID, in container: ModelContainer) -> Data? {
        struct SealedDTO {
            let ciphertext: Data
            let nonce: Data
            let aad: Data?
        }
        let dto: SealedDTO? = StoreMutationGate.withReadLock(for: container) {
            autoreleasepool { () -> SealedDTO? in
                let context = ModelContext(container)
                var descriptor = FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.id == itemID })
                descriptor.fetchLimit = 1
                descriptor.relationshipKeyPathsForPrefetching = [\.blob]
                guard let clip = (try? context.fetch(descriptor))?.first,
                      clip.sensitivityRaw == nil, !clip.isNSFW, !clip.analysisPending,
                      let blob = clip.blob,
                      !blob.aadBound || blob.item != nil else { return nil }
                return SealedDTO(
                    ciphertext: StoreMutationGate.copyDetached(blob.encryptedData),
                    nonce: StoreMutationGate.copyDetached(blob.nonceData),
                    aad: blob.associatedData
                )
            }
        }
        guard let dto else { return nil }
        let envelope = BlobEncryption.EncryptedEnvelope(ciphertext: dto.ciphertext, nonce: dto.nonce)
        return try? BlobEncryption().decrypt(envelope, associatedData: dto.aad)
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

@MainActor
private final class MenuAICapabilityCache {
    static let shared = MenuAICapabilityCache()

    struct Snapshot {
        let availability: AIAvailability
        let supportsVision: Bool
    }

    private var cached: Snapshot?
    private var fetchedAt: ContinuousClock.Instant?
    private var observer: (any NSObjectProtocol)?
    private static let ttl: Duration = .seconds(5)

    private init() {
        observer = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.invalidate() }
        }
    }

    func invalidate() {
        cached = nil
        fetchedAt = nil
    }

    func current() -> Snapshot {
        let now = ContinuousClock.now
        if let cached, let fetchedAt, now - fetchedAt < Self.ttl {
            return cached
        }
        let fresh = Snapshot(
            availability: AIAvailability.current,
            supportsVision: AppleIntelligenceClient.supportsVision
        )
        cached = fresh
        fetchedAt = now
        return fresh
    }
}
