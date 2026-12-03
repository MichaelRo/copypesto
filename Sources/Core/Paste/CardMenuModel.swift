// SPDX-License-Identifier: MIT

/// One command of a clip's menu. The Mac's context menu and the iOS long-press menu both draw their rows from the
/// order `CardMenuModel` returns; a view maps each case to its own control.
public enum CardMenuEntry: String, CaseIterable, Hashable, Sendable {
    /// Use
    case paste, pastePlain, copy, pasteAs, copyAs
    // Open
    case show, quickLook, preview, openLink, showInFinder, openWith, saveImage, saveToPhotos, decodeJWT, barcode
    case aiActions, share
    // Organize
    case pin, moveToCollection, mark, rename, editText, makeSnippet, editSnippet, showDetails, pasteShortcut
    case setExpiry, selectClips
    /// The rest
    case privacy, delete
}

/// What the Privacy submenu holds.
public enum CardPrivacyEntry: Hashable, Sendable {
    case markSensitive, secretChoice, hideAgain
}

/// The key equivalents a Mac menu item shows. One case triggers one item.
public enum CardMenuShortcut: Hashable, Sendable {
    case returnKey, shiftReturn, commandC, commandE, commandY, commandS, commandDelete
}

/// What the menu needs to know about one clip, as plain values: the type, whether it is covered, hidden or shown, and
/// what it carries. A fact that depends on a closure only the host has (a copy-only floating window cannot paste) is
/// passed in `unavailable`.
public struct CardMenuFacts: Equatable, Sendable {
    public enum Platform: Sendable { case mac, iOS }

    /// Whether the clip is covered and can be shown, or shown and can be hidden again.
    public enum Reveal: Sendable { case none, canShow, canHide }

    public var platform: Platform
    public var type: ClipboardType
    /// Covered for a screen share or by Hide Clip Contents: only paste, copy, Show and Delete remain (ADR 0028).
    public var isCovered = false
    /// A mask or a content-filter blur hides the clip (`CardConcealment.isConcealed`).
    public var isConcealed = false
    /// A secret the scan or the person hid (`sensitivity != nil`).
    public var isHiddenSecret = false
    public var reveal = Reveal.none
    public var isPending = false
    public var hasRecognizedText = false
    public var hasLinkPreview = false
    public var hasOpenableLink = false
    public var hasRevealableFile = false
    public var hasEntityActions = false
    public var hasPasteSplit = false
    public var canEditText = false
    public var canEditSnippet = false
    public var canMakeSnippet = false
    public var secretChoice: SecretChoice?
    public var unavailable: Set<CardMenuEntry> = []

    public init(platform: Platform, type: ClipboardType) {
        self.platform = platform
        self.type = type
    }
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
        var groups: [[CardMenuEntry]]
        if facts.isCovered {
            let privacy: [CardMenuEntry] = privacyEntries(facts).contains(.hideAgain) ? [.privacy] : []
            groups = [macUse(facts, covered: true), facts.reveal == .canShow ? [.show] : [], [], privacy]
        } else {
            groups = [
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

    private static func macOpen(_ facts: CardMenuFacts) -> [CardMenuEntry] {
        var open: [CardMenuEntry] = []
        let readable = !facts.isConcealed
        if facts.reveal == .canShow { open.append(.show) }
        if readable, !facts.isHiddenSecret, !facts.isPending { open.append(.quickLook) }
        if facts.type == .url, facts.hasOpenableLink { open.append(.openLink) }
        if facts.type == .file, facts.hasRevealableFile, readable { open.append(.showInFinder) }
        if facts.hasEntityActions, facts.type == .text || facts.type == .code { open.append(.openWith) }
        if facts.type == .image, readable { open.append(.saveImage) }
        if facts.type == .image, readable, !facts.isHiddenSecret, !facts.isPending { open.append(.barcode) }
        if facts.isHiddenSecret { open.append(.decodeJWT) }
        if readable { open.append(.aiActions) }
        return open
    }

    private static func macOrganize(_ facts: CardMenuFacts) -> [CardMenuEntry] {
        var organize: [CardMenuEntry] = [.pin, .moveToCollection, .mark, .rename]
        if textEditable(facts) { organize.append(.editText) }
        return organize + [.showDetails, .pasteShortcut, .setExpiry]
    }

    // MARK: iOS

    private static func iOSLayout(_ facts: CardMenuFacts) -> Layout {
        var top: [CardMenuEntry] = [.copy]
        if facts.reveal == .canShow {
            top.append(.show)
        } else if !facts.isConcealed {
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
        if facts.type == .image, readable, !facts.isHiddenSecret { open.append(.barcode) }
        if hasCopyAs(facts) { open.append(.copyAs) }
        if facts.isHiddenSecret { open.append(.decodeJWT) }
        if readable { open.append(.aiActions) }
        if facts.type == .image, readable { open.append(.saveToPhotos) }
        return open
    }

    private static func iOSOrganize(_ facts: CardMenuFacts) -> [CardMenuEntry] {
        guard !facts.isCovered else { return [.selectClips] }
        var organize: [CardMenuEntry] = [.moveToCollection, .mark, .showDetails]
        if textEditable(facts), !facts.canEditSnippet { organize.append(.editText) }
        if facts.canEditSnippet { organize.append(.editSnippet) }
        if facts.canMakeSnippet { organize.append(.makeSnippet) }
        organize.append(.selectClips)
        return organize
    }

    // MARK: Rules shared by both

    /// Edit Text belongs to text and code only, and only when the host's policy allows it for this clip.
    static func textEditable(_ facts: CardMenuFacts) -> Bool {
        (facts.type == .text || facts.type == .code) && facts.canEditText && !facts.isConcealed
    }

    /// Mark as Sensitive and Mark as Not Sensitive set the content filter's flag. A covered clip, a clip hidden as a
    /// secret (it has Treat as Secret and Not a Secret) and, on iOS, anything but an uncovered picture or link do not
    /// offer it.
    public static func canMarkSensitive(
        platform: CardMenuFacts.Platform, type: ClipboardType, isHiddenSecret: Bool, isCovered: Bool,
        isConcealed: Bool
    )
    -> Bool {
        guard !isCovered, !isHiddenSecret else { return false }
        switch platform {
        case .mac: return true
        case .iOS: return !isConcealed && (type == .image || type == .url)
        }
    }

    public static func privacyEntries(_ facts: CardMenuFacts) -> [CardPrivacyEntry] {
        var entries: [CardPrivacyEntry] = []
        if canMarkSensitive(
            platform: facts.platform, type: facts.type, isHiddenSecret: facts.isHiddenSecret,
            isCovered: facts.isCovered, isConcealed: facts.isConcealed
        ) {
            entries.append(.markSensitive)
        }
        if facts.secretChoice != nil, !facts.isCovered { entries.append(.secretChoice) }
        if facts.reveal == .canHide { entries.append(.hideAgain) }
        return entries
    }

    private static func hasPasteAs(_ facts: CardMenuFacts) -> Bool {
        !TextTransform.available(for: facts.type).isEmpty || facts.hasPasteSplit || canUseAsFile(facts)
    }

    private static func hasCopyAs(_ facts: CardMenuFacts) -> Bool {
        facts.type == .color || !TextTransform.available(for: facts.type).isEmpty
            || (facts.type == .image && facts.hasRecognizedText)
            || (facts.type == .url && facts.hasLinkPreview && !facts.isConcealed && !facts.isHiddenSecret)
            || canUseAsFile(facts)
    }

    private static func canUseAsFile(_ facts: CardMenuFacts) -> Bool {
        facts.platform == .mac && facts.type != .file && !facts.isHiddenSecret && !facts.isConcealed
            && !facts.isPending
    }

    /// The key equivalent an entry shows, if any. At most one visible entry has each, whatever the clip's state:
    /// Show and Hide Again share ⌘E and never appear together.
    public static func shortcut(of entry: CardMenuEntry, in facts: CardMenuFacts) -> CardMenuShortcut? {
        guard facts.platform == .mac else { return nil }
        switch entry {
        case .paste: return .returnKey
        case .pastePlain: return .shiftReturn
        case .copy: return .commandC
        case .show: return .commandE
        case .quickLook: return .commandY
        case .saveImage: return .commandS
        case .delete: return .commandDelete
        default: return nil
        }
    }

    /// ⌘E on Hide Again, inside the Privacy submenu, while a clip is shown.
    public static func hideAgainShortcut(in facts: CardMenuFacts) -> CardMenuShortcut? {
        facts.platform == .mac ? .commandE : nil
    }
}
