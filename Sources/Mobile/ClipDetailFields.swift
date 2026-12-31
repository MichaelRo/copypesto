// SPDX-License-Identifier: MIT
import PestoCore
import SwiftData
import SwiftUI

/// The detail's page around the clip's card (ADR 0016): the title above it, then the collection, color, expiry,
/// privacy and tag chips and the note, every one edited where it is shown. A change is saved through `ClipEditor`
/// (sealed, undoable, reported if it fails) when a field is submitted, loses focus or the detail closes, and only when
/// the text really changed.
struct ClipDetailFields<Card: View>: View {
    let item: ClipboardItem
    let collections: [Pinboard]
    let isConcealed: Bool
    /// A secret's note waits for Show, as in the Mac's clip window; any other covered clip keeps its note and tags.
    let hidesNote: Bool
    @ViewBuilder let card: () -> Card

    @Environment(MobileAppState.self) private var appState
    @Environment(\.pestoAccent) private var accent
    @Environment(\.scenePhase) private var scenePhase
    @State private var draft: ClipDetailsDraft
    @State private var baseline: ClipDetailsDraft
    @State private var newTag = ""
    @State private var addsTag = false
    @FocusState private var focused: ClipDetailsDraft.Field?

    init(
        item: ClipboardItem, collections: [Pinboard], isConcealed: Bool, hidesNote: Bool,
        @ViewBuilder card: @escaping () -> Card
    ) {
        self.item = item
        self.collections = collections
        self.isConcealed = isConcealed
        self.hidesNote = hidesNote
        self.card = card
        let stored = ClipDetailsDraft(title: item.customTitle, note: item.userNote, tags: item.tags)
        _draft = State(initialValue: stored)
        _baseline = State(initialValue: stored)
    }

    private var stored: ClipDetailsDraft {
        ClipDetailsDraft(title: item.customTitle, note: item.userNote, tags: item.tags)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(ClipDetailLayout.sections.filter { $0 != .similar }, id: \.self) { section in
                switch section {
                case .title: titleField
                case .content: card()
                case .chips: chipRow
                case .note: if hidesNote { hiddenNoteLine } else { noteField }
                case .similar: EmptyView()
                }
            }
        }
        .onSubmit(save)
        .onChange(of: focused) { _, now in
            if now != .tags { commitNewTag() }
            save()
            draft.reconcile(stored: stored, baseline: &baseline, editing: focused)
        }
        .onChange(of: stored) { _, latest in draft.reconcile(stored: latest, baseline: &baseline, editing: focused) }
        .onChange(of: hidesNote) { _, hides in if hides { save() } }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .background else { return }
            // The lock takes this page down; without it a half-typed tag waits for the person to come back.
            if AppDefaults.store.value(for: Setting.biometricLockEnabled) { commitNewTag() }
            save()
        }
        .onDisappear {
            commitNewTag()
            save()
        }
    }

    private var titleField: some View {
        TextField("Title", text: $draft.title)
            .font(.title2.bold())
            .textFieldStyle(.plain)
            .submitLabel(.done)
            .focused($focused, equals: .title)
            .accessibilityIdentifier(MobileAccessibilityID.clipTitleField)
    }

    private var chipRow: some View {
        ChipFlowLayout(spacing: 8) {
            AddToCollectionMenu(item: item, collections: collections, namesCurrent: true)
                .buttonStyle(MobileChipStyle(isActive: item.collectionID != nil, tint: nil))
                .accessibilityIdentifier(MobileAccessibilityID.clipCollectionChip)
            ClipPropertyChipRow(
                item: item, chips: ClipPropertyChips(item: item, state: appState, isConcealed: isConcealed)
            )
            tagChips
        }
    }

    @ViewBuilder
    private var tagChips: some View {
        ForEach(draft.cleanTags, id: \.self) { tag in
            Menu {
                Button("Remove Tag", systemImage: "minus.circle", role: .destructive) {
                    draft.removeTag(tag)
                    save()
                }
            } label: {
                Text(verbatim: "#\(tag)")
            }
            .buttonStyle(MobileChipStyle(isActive: false, tint: nil))
            .accessibilityLabel(Text("Tag \(tag)"))
        }
        if addsTag {
            TextField("Tag", text: $newTag)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .font(.subheadline)
                .frame(minWidth: 80, maxWidth: 180)
                .padding(.horizontal, MobileChipStyle.horizontalInset)
                .frame(minHeight: 34)
                .overlay(Capsule().strokeBorder(accent, lineWidth: 1))
                .focused($focused, equals: .tags)
                .onSubmit(commitNewTag)
                .accessibilityIdentifier(MobileAccessibilityID.newTagField)
        } else {
            Button {
                addsTag = true
                focused = .tags
            } label: {
                Label("Tag", systemImage: "plus")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(accent)
                    .padding(.horizontal, MobileChipStyle.horizontalInset)
                    .frame(minHeight: 34)
                    .overlay(Capsule().strokeBorder(accent, style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                    .frame(minHeight: TouchTarget.minimum)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Add Tag"))
            .accessibilityIdentifier(MobileAccessibilityID.addTagButton)
        }
    }

    /// Said for every secret, so it does not tell whether there is a note.
    private var hiddenNoteLine: some View {
        Text("Show the clip to see or add a note.")
            .font(.footnote)
            .pestoQuiet()
            .accessibilityIdentifier(MobileAccessibilityID.hiddenNoteLine)
    }

    private var noteField: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Note")
                .font(.caption.weight(.semibold))
                .pestoQuiet()
                .accessibilityHidden(true)
            TextField("Add a note", text: $draft.note, axis: .vertical)
                .lineLimit(1...8)
                .textFieldStyle(.plain)
                .focused($focused, equals: .note)
                .accessibilityLabel(Text("Note"))
                .accessibilityIdentifier(MobileAccessibilityID.clipNoteField)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.05), in: .rect(cornerRadius: 12, style: .continuous))
        .contentShape(.rect)
        .onTapGesture { focused = .note }
    }

    private func commitNewTag() {
        guard addsTag else { return }
        addsTag = false
        let typed = newTag
        newTag = ""
        guard !typed.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        draft.addTags(typed)
        save()
    }

    private func save() {
        guard let context = item.modelContext else { return }
        draft.save(to: item, baseline: &baseline, with: appState.clipEditor(context: context))
    }
}
