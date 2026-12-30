// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// The Clip window's row of properties under the card (ADR 0016): Pinned, the collection, the color, the expiry and
/// the privacy state when set, the tags, and a field for a new tag. Each change goes through `ClipEditor` (or the pin
/// and secret paths the card menu uses), so it is recorded for Undo once.
struct ClipWindowChips: View {
    let item: ClipboardItem
    let editor: ClipEditor
    let collections: [Pinboard]
    var report: (String) -> Void = { _ in }
    @Environment(AppState.self) private var appState
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.locale) private var locale
    @AppStorage(Setting.nsfwMode) private var nsfwModeRaw: String
    private static let tagLineHeight: CGFloat = 13
    @State private var newTag = ""
    @FocusState private var tagFocused: Bool

    static func pinChip(isPinned: Bool) -> (label: String, icon: String) {
        isPinned
            ? (String(localized: "Pinned"), "pin.fill")
            : (String(localized: "Pin"), "pin")
    }

    var body: some View {
        let pin = Self.pinChip(isPinned: item.isPinned)
        PlaceholderFlowLayout(spacing: 6) {
            PestoChip(
                label: pin.label,
                icon: pin.icon,
                isActive: item.isPinned,
                action: togglePin
            )
            .accessibilityIdentifier(AccessibilityID.clipInspectorPinned)
            PestoChip(
                label: collectionName, icon: collection?.symbolName ?? "tray", isActive: false,
                menuItems: collectionMenu, action: {}
            )
            .accessibilityIdentifier(AccessibilityID.clipInspectorCollection)
            PestoChip(
                label: item.mark.map { $0.name ?? $0.rawValue } ?? String(localized: "Color"),
                icon: item.mark == nil ? "circle" : nil, iconImage: item.mark.map(MarkMenuImage.make), tint: markColor,
                isActive: false,
                menuItems: colorMenu, action: {}
            )
            .accessibilityIdentifier(AccessibilityID.clipInspectorColor)
            if let slot = item.pinnedHotkeyIndex {
                PestoChip(
                    label: "\u{2303}\(slot)", icon: "keyboard", isActive: false, menuItems: actions.shortcutItems,
                    action: {}
                )
                .accessibilityLabel(Text("Paste shortcut Control \(slot)"))
                .accessibilityIdentifier(AccessibilityID.clipInspectorShortcut)
            }
            if let expiresAt = item.expiresAt {
                PestoChip(
                    label: expiryLabel(expiresAt), icon: expiresAt == .distantPast ? "flame" : "clock",
                    isActive: false, menuItems: ClipWindowActions.expiryItems(item: item, set: actions.setExpiry),
                    action: {}
                )
                .accessibilityIdentifier(AccessibilityID.clipInspectorExpiry)
            }
            ForEach(privacyChips, id: \.label) { chip in
                PestoChip(label: chip.label, icon: chip.icon, isActive: false, menuItems: chip.items, action: {})
            }
            ForEach(item.tags, id: \.self) { tag in
                PestoChip(
                    label: "#\(tag)", isActive: false,
                    menuItems: [.action(String(localized: "Remove Tag")) { removeTag(tag) }], action: {}
                )
                .accessibilityLabel(Text("Tag \(tag)"))
            }
            tagField
        }
        .onChange(of: tagFocused) { _, focused in if !focused { addTag() } }
        .onDisappear(perform: addTag)
    }

    /// A dashed capsule at the end of the row: Return adds the tag, Delete in the empty field takes the last one off,
    /// and
    /// a tag still typed when the window closes is kept, as Esc keeps every edit.
    private var tagField: some View {
        TextField("Tag", text: $newTag, prompt: Text("+ Tag"))
            .textFieldStyle(.plain)
            .font(.caption.weight(.medium))
            // A field measured before its font is set reports the height of body text, so the text hangs from the top.
            .frame(width: 80, height: Self.tagLineHeight, alignment: .top)
            .padding(.horizontal, 9)
            .frame(minHeight: 24)
            .overlay(
                Capsule(style: .circular).strokeBorder(
                    .secondary.opacity(0.6),
                    style: StrokeStyle(lineWidth: 1, dash: [3, 3])
                )
            )
            .focused($tagFocused)
            .onSubmit(addTag)
            .onKeyPress(.delete) {
                guard newTag.isEmpty, let last = item.tags.last else { return .ignored }
                removeTag(last)
                return .handled
            }
            .accessibilityLabel("Add a tag")
            .accessibilityIdentifier(AccessibilityID.clipInspectorTagField)
    }

    // MARK: Collection

    private var collection: Pinboard? {
        collections.first { $0.id == item.collectionID }
    }

    private var collectionName: String {
        collection?.name ?? String(localized: "No Collection")
    }

    private var collectionMenu: [PopUpMenuItem] {
        [.choice(String(localized: "None"), isOn: item.collectionID == nil) { setCollection(nil) }, .divider]
            + collections.map { board in
                .choice(board.name, isOn: item.collectionID == board.id) { setCollection(board.id) }
            }
    }

    private func setCollection(_ id: UUID?) {
        guard canSave, item.collectionID != id else { return }
        editor.edit(item) {
            $0.collectionID = id
            $0.collectionOrder = nil
        }
    }

    // MARK: Color

    private var markColor: Color? {
        guard let mark = item.mark else { return nil }
        return ClipMarkStyle.hex(mark, dark: colorScheme == .dark).flatMap { Color(hex: $0) }
    }

    private var colorMenu: [PopUpMenuItem] {
        var items: [PopUpMenuItem] = ClipMark.allCases.map { mark in
            .choice(mark.name ?? mark.rawValue, isOn: item.mark == mark) { setMark(mark) }
        }
        if item.mark != nil {
            items += [.divider, .action(String(localized: "Remove Color")) { setMark(nil) }]
        }
        return items
    }

    /// A color is sent as chosen; `ClipMark.choosing` decides whether it marks the clip or takes the mark off.
    private func setMark(_ chosen: ClipMark?) {
        guard canSave else { return }
        let mark = chosen.flatMap { ClipMark.choosing($0, over: [item.mark]) }
        guard mark != item.mark else { return }
        editor.edit([item]) { $0.mark = mark }
    }

    // MARK: Expiry

    private func expiryLabel(_ date: Date) -> String {
        if date == .distantPast { return String(localized: "Burn After Paste") }
        let relative = date.formatted(.relative(presentation: .named).locale(locale))
        return String(localized: "Expires \(relative)")
    }

    // MARK: Privacy

    private struct PrivacyChip {
        let label: String
        let icon: String
        let items: [PopUpMenuItem]
    }

    /// Shown only when the clip is sensitive or a secret; each chip's menu holds the one way back (ADR 0016).
    private var privacyChips: [PrivacyChip] {
        var chips: [PrivacyChip] = []
        if actions.isSensitive {
            chips.append(PrivacyChip(
                label: String(localized: "Sensitive"), icon: "eye.slash", items: actions.sensitiveItems
            ))
        }
        if item.sensitivityRaw != nil {
            chips.append(PrivacyChip(label: String(localized: "Secret"), icon: "lock", items: actions.secretItems))
        }
        return chips
    }

    private var actions: ClipWindowActions {
        ClipWindowActions(
            item: item, editor: editor, appState: appState, nsfwMode: NSFWMode(rawValue: nsfwModeRaw) ?? .blur,
            report: report
        )
    }

    // MARK: Tags and pin

    /// A save never touches a deleted clip or a locked history (the window can outlive either for a moment).
    private var canSave: Bool {
        !item.isDeleted && item.modelContext != nil && !appState.isHistoryLockedNow()
    }

    private func addTag() {
        let typed = newTag
        newTag = ""
        guard canSave, !typed.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        let updated = ClipDetailsEdit.adding(typed, to: item.tags)
        guard updated != item.tags else { return }
        editor.edit(item) { $0.tags = updated }
    }

    private func removeTag(_ tag: String) {
        guard canSave else { return }
        editor.edit(item) { $0.tags = ClipDetailsEdit.removing(tag, from: $0.tags) }
    }

    private func togglePin() {
        guard canSave else { return }
        let id = item.id
        let failure: String.LocalizationValue = item.isPinned
            ? "Couldn\u{2019}t unpin the clip" : "Couldn\u{2019}t pin the clip"
        Task {
            await appState.attempt(failure) {
                _ = try await appState.unlockedStorage?.togglePinned(id: id)
            }
        }
    }
}
