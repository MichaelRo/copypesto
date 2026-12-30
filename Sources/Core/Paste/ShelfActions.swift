// SPDX-License-Identifier: MIT
#if os(macOS)
import Foundation

/// Which click the card saw. `activate` is the accessibility action: one step, because a VoiceOver user cannot
/// double-click.
public enum ShelfClick: Equatable, Sendable {
    case single
    case double
    case activate
}

/// What a click on a card does (ADR 0009). A single click only moves focus, as in a list in Finder; a double click
/// pastes, so a stray click never sends text into another app. The shelf and the floating window share one grid, so the
/// choice is made here, where a test can reach it, and the view only acts on it. A double click arrives as a single
/// click first and then as a double, so a card that toggled on the first must be left alone by the second.
public enum ShelfTap: Equatable, Sendable {
    case copy
    case toggleSelection
    case focus
    case paste
    case ignore

    /// `pastesOnClick` is the floating window with auto-paste on: it stays open, so one click is the whole gesture.
    public static func route(
        copyOnly: Bool, pastesOnClick: Bool = false, hasSelection: Bool, extendsSelection: Bool, click: ShelfClick
    )
    -> ShelfTap {
        switch click {
        case .activate:
            if copyOnly { return .copy }
            return hasSelection ? .toggleSelection : .paste
        case .double:
            return copyOnly || pastesOnClick || hasSelection || extendsSelection ? .ignore : .paste
        case .single:
            if copyOnly { return .copy }
            if hasSelection || extendsSelection { return .toggleSelection }
            return pastesOnClick ? .paste : .focus
        }
    }
}

/// What a delete removes. The Delete key and a card's own Delete used to remove one clip even with several selected,
/// so a person who selected five and pressed Delete removed one and had to do it four more times.
public enum ShelfDeletion {
    /// The Delete key: the selection, or the focused clip when nothing is selected.
    public static func targets(selection: [UUID], focused: UUID?) -> [UUID] {
        if !selection.isEmpty { return selection }
        return focused.map { [$0] } ?? []
    }

    /// A card's menu: the selection when the card is part of a selection of several, otherwise that card alone.
    public static func targets(selection: [UUID], requestedFor card: UUID) -> [UUID] {
        ShelfBulk.targets(selection: selection, requestedFor: card)
    }

    /// What the question calls a clip: its title or how its card reads, and never more than the card shows.
    /// `isCovered` is a content-filter blur or the cover of a screen share; a secret's preview is already masked.
    public static func name(of item: ClipboardItem, isCovered: Bool) -> String {
        let isMasked = item.sensitivityRaw == nil || item.sensitivityMaskedPreview != nil
        guard !isCovered, !item.analysisPending, isMasked else { return String(localized: "a hidden clip") }
        if let title = item.customTitle?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty {
            return quoted(title)
        }
        let kind = item.type.presentation.label
        if item.type == .image { return kind }
        let text = item.type == .file
            ? FileClip.spokenDescription(of: item.displayPreviewText, missingCount: 0) : item.gridPreview
        let line = text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty }
        return line.map(quoted) ?? kind
    }

    /// What the question names: the one clip, or those the person cannot see now.
    public enum Named: Equatable, Sendable {
        case nothing
        case clip(String)
        case notShown(String)

        public var line: String? {
            switch self {
            case .nothing: nil
            case let .clip(name): name
            case let .notShown(names): String(localized: "Not shown now: \(names)")
            }
        }
    }

    /// A clip that is not on the shelf is always said to be so, also when it is the only one: the focused card would
    /// otherwise pass for it.
    public static func named(_ ids: [UUID], shown: Set<UUID>, name: (UUID) -> String?) -> Named {
        let hidden = ids.filter { !shown.contains($0) }
        if !hidden.isEmpty { return .notShown(list(hidden.compactMap(name))) }
        guard ids.count == 1, let only = ids.first.flatMap(name) else { return .nothing }
        return .clip(only)
    }

    /// Up to three names, then how many more.
    public static func list(_ names: [String]) -> String {
        let shown = names.prefix(3).joined(separator: String(localized: ", "))
        let more = names.count - 3
        return more > 0 ? String(localized: "\(shown) and \(more) more") : shown
    }

    private static func quoted(_ text: String) -> String {
        let short = text.count > 60 ? text.prefix(59).trimmingCharacters(in: .whitespaces) + "\u{2026}" : text
        return "\u{201C}\(short)\u{201D}"
    }
}

/// How a single-clip paste proceeds. The floating window stays on screen and pastes in place; the shelf closes first
/// and
/// the paste runs in its hide animation (`OverlayWindowController.hide(completion:)`).
public enum ShelfPaste: Equatable, Sendable {
    case ignore
    case inPlace
    case closeShelfThenPaste
    /// The floating window set to copy only: the clip goes to the clipboard and nothing is pasted.
    case copy

    public static func route(
        isLocked: Bool,
        isPasting: Bool,
        pinnedWindow: Bool,
        copyOnly: Bool = false
    )
    -> ShelfPaste {
        if isLocked || isPasting { return .ignore }
        if copyOnly { return .copy }
        return pinnedWindow ? .inPlace : .closeShelfThenPaste
    }
}

public enum QuickPasteLast {
    /// Which history entry Quick Paste Last pastes: the one before what is on the clipboard now. That is the second
    /// clip, unless the clipboard holds a copy the history never kept (an excluded app, a concealed copy, a copy from
    /// another device with the setting off), in which case the newest clip is the previous one.
    public static func index(historyCount: Int, boardHoldsUnrecordedCopy: Bool) -> Int? {
        let index = boardHoldsUnrecordedCopy ? 0 : 1
        return historyCount > index ? index : nil
    }
}

public extension PasteStack.Item {
    /// A stack item made from a clip without touching the pasteboard: the blob is decrypted now, so everything the
    /// stack will paste is captured when it is made. Returns `nil` when a blob is present but fails to decrypt.
    init?(clip item: ClipboardItem) {
        let display = item.displayPreviewText
        // The stack panel shows `previewText` unless there is a label; a secret shows its mask there as it does on its
        // card (invariant 4). An unrecognized future sensitivity raw value still stays masked rather than falling back
        // to plaintext.
        let shown = if item.sensitivityRaw != nil {
            item.localizedMaskedPreview ?? String(localized: "Hidden clip")
        } else {
            display
        }
        let label = Self.panelLabel(of: item)
        let isText = item.type == .text || item.type == .code
        if let blob = item.blob {
            guard let plaintext = blob.decryptedData() else { return nil }
            let rich = blob.decryptedRichPayload()
            let textString = String(data: plaintext, encoding: .utf8) ?? display
            let payloadKind: PasteCoordinator.PayloadKind = if !isText {
                .nonText
            } else if rich != nil {
                .richText(textString)
            } else {
                .text(textString)
            }
            self.init(
                previewText: shown,
                label: label,
                payloadKind: payloadKind,
                pasteboardData: plaintext,
                pasteboardType: blob.mimeType,
                richPayload: rich,
                isProtected: item.sensitivityRaw != nil,
                sourceItemID: item.id
            )
        } else {
            self.init(
                previewText: shown, label: label, payloadKind: isText ? .text(display) : .nonText,
                isProtected: item.sensitivityRaw != nil,
                sourceItemID: item.id
            )
        }
    }

    /// The person's title, a cover's name for what it hides, or a picture's size; nil when the clip's text says it.
    private static func panelLabel(of item: ClipboardItem) -> String? {
        if let title = item.customTitle?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty {
            return title
        }
        if item.localizedMaskedPreview != nil { return nil }
        let isPicture = item.type == .image
        if CardConcealment(item: item, nsfwMode: .current()).isConcealed {
            return isPicture ? String(localized: "Hidden picture") : String(localized: "Hidden clip")
        }
        guard isPicture else { return nil }
        guard let width = item.pixelWidth, let height = item.pixelHeight else { return String(localized: "Picture") }
        let size = "\(width) × \(height)"
        return String(localized: "Picture, \(size)")
    }

    /// The text a stack writes for an item with no stored bytes: what the item pastes. Never `previewText`, which is
    /// what the stack's panel shows and, for a secret, its mask.
    var textToWrite: String {
        switch payloadKind {
        case let .text(text), let .richText(text): text
        case .nonText: previewText
        }
    }

    /// One plain-text item per part of `text`, cut to the stack's limits by the parts' own sizes, and how many were
    /// left out (ADR 0009). A secret's parts stay protected and show only a mask.
    static func parts(
        of text: String, by split: StackSplit, isProtected: Bool
    )
    -> (items: [PasteStack.Item], leftOut: Int) {
        let mask = SensitiveContentDetector.localizedMask(for: .password)
        let (kept, leftOut) = PasteStack.limited(StackSplit.parts(of: text, by: split), byteSize: { $0.utf8.count })
        let items = kept.map { part in
            PasteStack.Item(previewText: isProtected ? mask : part, payloadKind: .text(part), isProtected: isProtected)
        }
        return (items, leftOut)
    }
}
#endif
