// SPDX-License-Identifier: MIT

/// One command of a clip's menu. The Mac's context menu and the iOS long-press menu both draw their rows from the
/// order `CardMenuModel` returns; a view maps each case to its own control.
public enum CardMenuEntry: String, CaseIterable, Hashable, Sendable {
    /// Use
    case paste, pastePlain, copy, pasteAs, copyAs
    /// Use, on a selection of several
    case pasteAll, pasteOneByOne
    // Open
    case show, hideAgain, quickLook, preview, openLink, showInFinder, openWith, saveImage, saveToPhotos, decodeJWT
    case barcode, aiActions, share
    // Organize
    case pin, moveToCollection, mark, rename, editText, showDetails, pasteShortcut
    case setExpiry, selectClips
    /// The rest
    case privacy, delete
}

/// What the Privacy submenu holds.
public enum CardPrivacyEntry: Hashable, Sendable {
    case markSensitive, coverApp, secretChoice, setExpiry, hideAgain
}

/// The key equivalents a Mac menu item shows. One case triggers one item.
public enum CardMenuShortcut: Hashable, Sendable {
    case shiftReturn, commandC, commandE, commandY, commandS, commandI, commandP, shiftCommandP, commandDelete
}

/// The one order of a clip's menu on the Mac and on iOS (owner, 2026-12-03): use it, open it, organize it, privacy,
/// delete. Delete is last and alone on the Mac and is the red button of the top row on iOS.
public enum CardMenuModel {
    public struct Layout: Equatable, Sendable {
        /// iOS only: the row of buttons above the menu.
        public var topRow: [CardMenuEntry]
        public var groups: [[CardMenuEntry]]

        /// Every entry in reading order.
        public var all: [CardMenuEntry] {
            topRow + groups.flatMap(\.self)
        }
    }

    public static func layout(for facts: CardMenuFacts) -> Layout {
        switch facts.platform {
        case .mac: macLayout(facts)
        case .iOS: iOSLayout(facts)
        }
    }

    // MARK: Mac

    private static func macLayout(_ facts: CardMenuFacts) -> Layout {
        let hasPrivacy = !privacyEntries(facts).isEmpty
        let revealGroup: [CardMenuEntry] = switch facts.reveal {
        case .canShow: [.show]
        case .canHide: [.hideAgain]
        case .none: []
        }
        var groups: [[CardMenuEntry]] = if facts.isCovered {
            [
                facts.selectionCount > 1 ? macUseSelection(facts) : macUse(facts, covered: true),
                revealGroup, [], []
            ]
        } else if facts.selectionCount > 1 {
            [
                macUseSelection(facts), revealGroup,
                (facts.offersSelect ? [.selectClips] : []) + [.pin, .moveToCollection, .mark, .setExpiry],
                hasPrivacy ? [.privacy] : []
            ]
        } else {
            [
                macUse(facts, covered: false), macOpen(facts), macOrganize(facts), hasPrivacy ? [.privacy] : []
            ]
        }
        groups.append([.delete])
        let kept = groups.map { $0.filter { !facts.unavailable.contains($0) || $0 == .delete } }
        return Layout(topRow: [], groups: kept.filter { !$0.isEmpty })
    }

    private static func macUse(_ facts: CardMenuFacts, covered: Bool) -> [CardMenuEntry] {
        var use: [CardMenuEntry] = [.paste]
        if ShelfKeyGate.plainPasteAllowed(for: facts.type) { use.append(.pastePlain) }
        use.append(.copy)
        if !covered, hasPasteAs(facts) { use.append(.pasteAs) }
        if !covered, hasCopyAs(facts) { use.append(.copyAs) }
        return use
    }

    /// A selection offers what acts on all of it. Its texts can be joined into one paste or copy; anything else is
    /// pasted one by one.
    private static func macUseSelection(_ facts: CardMenuFacts) -> [CardMenuEntry] {
        facts.selectionIsText ? [.pasteAll, .pasteOneByOne, .copy] : [.pasteOneByOne]
    }

    private static func macOpen(_ facts: CardMenuFacts) -> [CardMenuEntry] {
        var open: [CardMenuEntry] = []
        let readable = !facts.isConcealed
        switch facts.reveal {
        case .canShow: open.append(.show)
        case .canHide: open.append(.hideAgain)
        case .none: break
        }
        if readable, !facts.isHiddenSecret, !facts.isPending { open.append(.quickLook) }
        if facts.type == .url, facts.hasOpenableLink, readable { open.append(.openLink) }
        if facts.type == .file, facts.hasRevealableFile, readable { open.append(.showInFinder) }
        if facts.hasEntityActions, facts.type == .text || facts.type == .code, readable { open.append(.openWith) }
        if facts.type == .image, readable, !facts.isHiddenSecret, !facts.isPending { open.append(.saveImage) }
        if facts.type == .image, readable, !facts.isHiddenSecret, !facts.isPending { open.append(.barcode) }
        if facts.isHiddenSecret { open.append(.decodeJWT) }
        if readable { open.append(.aiActions) }
        if readable, !facts.isHiddenSecret, !facts.isPending, !facts.isCovered { open.append(.share) }
        return open
    }

    private static func macOrganize(_ facts: CardMenuFacts) -> [CardMenuEntry] {
        var organize: [CardMenuEntry] = [
            .pin,
            .moveToCollection,
            .mark,
            .rename,
            .showDetails,
            .pasteShortcut,
            .setExpiry
        ]
        if facts.offersSelect {
            organize.insert(.selectClips, at: 0)
        }
        return organize
    }

    // MARK: iOS

    private static func iOSLayout(_ facts: CardMenuFacts) -> Layout {
        var top: [CardMenuEntry] = [.copy]
        if facts.reveal == .canShow {
            top.append(.show)
        } else if !facts.isConcealed, !facts.isHiddenSecret, !facts.isPending {
            top.append(.share)
        }
        if !facts.isCovered { top.append(.pin) }
        top.append(.delete)

        let privacy: [CardMenuEntry] = if facts.isCovered {
            privacyEntries(facts).contains(.hideAgain) ? [.privacy] : []
        } else {
            privacyEntries(facts).isEmpty ? [] : [.privacy]
        }
        let groups = [iOSOpen(facts), iOSOrganize(facts), privacy].map { group in
            group.filter { !facts.unavailable.contains($0) }
        }
        return Layout(
            topRow: top.filter { !facts.unavailable.contains($0) || $0 == .delete },
            groups: groups.filter { !$0.isEmpty }
        )
    }

    private static func iOSOpen(_ facts: CardMenuFacts) -> [CardMenuEntry] {
        guard !facts.isCovered else { return [] }
        var open: [CardMenuEntry] = []
        let readable = !facts.isConcealed
        if !facts.isHiddenSecret, readable { open.append(.preview) }
        if facts.type == .url, facts.hasOpenableLink, readable { open.append(.openLink) }
        if facts.hasEntityActions, facts.type == .text || facts.type == .code, readable, !facts.isHiddenSecret {
            open.append(.openWith)
        }
        if facts.type == .image, readable, !facts.isHiddenSecret { open.append(.barcode) }
        if hasCopyAs(facts) { open.append(.copyAs) }
        if facts.isHiddenSecret { open.append(.decodeJWT) }
        if readable { open.append(.aiActions) }
        if facts.type == .image, readable { open.append(.saveToPhotos) }
        return open
    }

    private static func iOSOrganize(_ facts: CardMenuFacts) -> [CardMenuEntry] {
        guard !facts.isCovered else { return [.selectClips] }
        return [.moveToCollection, .mark, .rename, .showDetails, .selectClips]
    }

    // MARK: Rules shared by both

    /// Edit belongs to every text-backed clip kind (`TextEditOutcome.isEditable`), and only when the host's
    /// policy allows it for this clip.
    public static func textEditable(_ facts: CardMenuFacts) -> Bool {
        TextEditOutcome.isEditable(type: facts.type, analysisPending: facts.isPending)
            && facts.canEditText && !facts.isConcealed
    }

    /// Mark as Sensitive and Mark as Not Sensitive cover a clip in every filter mode (ADR 0003). A covered clip
    /// (screen share / Hide Clip Contents), a clip hidden as a secret (it has Treat as Secret and Not a Secret), and a
    /// clip still awaiting analysis do not offer it; a blurred sensitive-content clip does on both platforms so false
    /// positives and manual marks can be reversed directly from Privacy. Every clip type can be marked.
    public static func canMarkSensitive(
        platform _: CardMenuFacts.Platform, type _: ClipboardType, isHiddenSecret: Bool, isCovered: Bool,
        isConcealed _: Bool, isPending: Bool = false
    )
    -> Bool {
        !isCovered && !isHiddenSecret && !isPending
    }

    public static func privacyEntries(_ facts: CardMenuFacts) -> [CardPrivacyEntry] {
        var entries: [CardPrivacyEntry] = []
        if facts.selectionCount > 1 { return selectionPrivacyEntries(facts) }
        if canMarkSensitive(
            platform: facts.platform, type: facts.type, isHiddenSecret: facts.isHiddenSecret,
            isCovered: facts.isCovered, isConcealed: facts.isConcealed, isPending: facts.isPending
        ) {
            entries.append(.markSensitive)
        }
        if facts.coverAppName != nil, !facts.isCovered { entries.append(.coverApp) }
        if facts.secretChoice != nil, !facts.isCovered { entries.append(.secretChoice) }
        if facts.platform == .iOS, !facts.isCovered, !facts.unavailable.contains(.setExpiry) {
            entries.append(.setExpiry)
        }
        if facts.platform == .iOS, facts.reveal == .canHide { entries.append(.hideAgain) }
        return entries
    }

    /// Not a Secret and Always Cover Clips from an app are decided one clip at a time (ADR 0003, ADR 0015).
    private static func selectionPrivacyEntries(_ facts: CardMenuFacts) -> [CardPrivacyEntry] {
        var entries: [CardPrivacyEntry] = []
        if facts.selectionCanBeMarked { entries.append(.markSensitive) }
        if facts.selectionCanBeSecret { entries.append(.secretChoice) }
        if facts.platform == .iOS, facts.reveal == .canHide { entries.append(.hideAgain) }
        return entries
    }

    private static func hasPasteAs(_ facts: CardMenuFacts) -> Bool {
        guard !facts.isHiddenSecret, !facts.isConcealed else { return false }
        return !TextTransform.available(for: facts.type).isEmpty || facts.hasPasteSplit
            || (facts.type != .color && canUseAsFile(facts))
    }

    private static func hasCopyAs(_ facts: CardMenuFacts) -> Bool {
        guard !facts.isHiddenSecret, !facts.isConcealed else { return false }
        return facts.type == .color || !TextTransform.available(for: facts.type).isEmpty
            || (facts.type == .image && facts.hasRecognizedText)
            || (facts.type == .url && facts.hasLinkPreview)
            || canUseAsFile(facts)
    }

    private static func canUseAsFile(_ facts: CardMenuFacts) -> Bool {
        facts.platform == .mac && facts.type != .file && !facts.isHiddenSecret && !facts.isConcealed
            && !facts.isPending
    }

    /// The key equivalent an entry shows, if any. At most one visible entry has each, whatever the clip's state:
    /// Show and Hide Again share ⌘E and never appear together. None is a bare Return: a menu gives that key to its
    /// equivalent before the highlighted row, so Return on Copy or Delete pasted.
    public static func shortcut(of entry: CardMenuEntry, in facts: CardMenuFacts) -> CardMenuShortcut? {
        guard facts.platform == .mac else { return nil }
        switch entry {
        case .pastePlain: return .shiftReturn
        case .copy: return .commandC
        case .pasteAll: return .commandP
        case .pasteOneByOne: return .shiftCommandP
        case .show, .hideAgain: return .commandE
        case .quickLook: return .commandY
        case .saveImage: return .commandS
        case .showDetails: return .commandI
        case .delete: return .commandDelete
        default: return nil
        }
    }

    /// The Option-key (`⌥`) alternate command for a primary Mac menu row, if any. Never offered on covered clips,
    /// multi-selections, or where the underlying command is gated off.
    public static func alternate(of entry: CardMenuEntry, in facts: CardMenuFacts) -> CardMenuAlternate? {
        guard facts.platform == .mac, !facts.isCovered, facts.selectionCount == 1 else { return nil }
        switch entry {
        case .paste:
            let keptOutOfTopLevel = !TextTransform.available(for: facts.type).isEmpty || facts.hasPasteSplit
                || facts.type == .color
            return canUseAsFile(facts) && keptOutOfTopLevel && !facts.unavailable.contains(.pasteAs)
                ? .pasteAsFile : nil
        case .copy:
            return ShelfKeyGate.plainPasteAllowed(for: facts.type) && !facts.isConcealed
                && !facts.unavailable.contains(.copyAs) ? .copyPlain : nil
        case .saveImage:
            return facts.type == .image && !facts.isConcealed && !facts.isHiddenSecret && !facts.isPending
                && !facts.unavailable.contains(.saveImage) ? .saveImageAs : nil
        default:
            return nil
        }
    }

    /// ⌘E on Hide Again (kept for callers checking the shortcut of Hide Again directly).
    public static func hideAgainShortcut(in facts: CardMenuFacts) -> CardMenuShortcut? {
        facts.platform == .mac ? .commandE : nil
    }
}
