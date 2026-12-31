// SPDX-License-Identifier: MIT
import PestoCore
import SwiftData
import SwiftUI
import UIKit

struct SettingsHistorySection: View {
    @Environment(MobileAppState.self) private var appState
    @Environment(\.pestoAccent) private var accent
    @Environment(\.dynamicTypeSize) private var typeSize
    @Query(sort: \Pinboard.sortOrder) private var collections: [Pinboard]
    @AppStorage(Setting.cardTapAction) private var cardTapActionRaw: String
    @AppStorage(Setting.addsCopiesOnOpen) private var addsCopiesOnOpen: Bool
    @AppStorage(Setting.defaultPasteCollectionID) private var defaultPasteCollectionID: String
    @AppStorage(Setting.retentionDays) private var retentionDays: Int
    @AppStorage(Setting.retentionMaxItems) private var retentionMaxItems: Int
    @State private var pendingRetention: PendingRetention?

    var body: some View {
        Section {
            cardTapRow
            if cardTapChoice.wrappedValue == .open {
                Text("Pictures open in Preview, other clips in Details. Each clip except a file gets a Copy button.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .listRowSeparator(.hidden, edges: .top)
            }
            Toggle("Add copies when Pesto opens", isOn: $addsCopiesOnOpen)
                .accessibilityIdentifier(MobileAccessibilityID.addsCopiesToggle)
                .onChange(of: addsCopiesOnOpen) { _, on in
                    if on { Task { await appState.clipboardDidBecomeActive() } }
                }
            if addsCopiesOnOpen {
                AutomaticCaptureStatusRow(status: appState.automaticCaptureStatus)
                Button("Open \(MobileOSName.current) Paste Settings", systemImage: "arrow.up.right") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        appState.openExternally(url)
                    }
                }
            }
            if !manualCollections.isEmpty {
                Picker("Save pasted clips to", selection: defaultPasteBinding) {
                    Text("All Clips").tag("")
                    ForEach(manualCollections) { board in
                        Text(board.name).tag(board.id.uuidString)
                    }
                }
                .tint(accent)
                .id(accent)
            }
            Picker("Keep clips for", selection: retentionDaysChoice) {
                ForEach(RetentionChoices.ageDays, id: \.self) { Text(RetentionChoices.ageLabel($0)).tag($0) }
                if !RetentionChoices.isPresetAge(retentionDays) {
                    Text(String(localized: "Custom (\(retentionDays) days)")).tag(retentionDays)
                }
            }
            .tint(accent)
            .id(accent)
            .accessibilityIdentifier(MobileAccessibilityID.retentionAgePicker)
            .modifier(confirmation(.age))
            Picker("Keep at most", selection: retentionMaxItemsChoice) {
                ForEach(RetentionChoices.itemCounts, id: \.self) { Text("\($0.formatted()) clips").tag($0) }
                if !RetentionChoices.isPresetCount(retentionMaxItems) {
                    Text(String(localized: "Custom (\(retentionMaxItems) clips)")).tag(retentionMaxItems)
                }
            }
            .tint(accent)
            .id(accent)
            .modifier(confirmation(.count))
        } header: {
            SettingsSectionHeader(title: "History & Capture", symbol: "clock.arrow.circlepath")
        } footer: {
            let os = MobileOSName.current
            if manualCollections.isEmpty {
                Text(
                    "Pinned clips are always kept. To skip the \(os) paste prompt when Pesto opens, set Paste from " +
                        "Other Apps to Allow in \(os) Settings."
                )
            } else {
                Text(
                    "Pinned clips and clips in a collection are never removed by retention or Clear History. " +
                        "To skip the \(os) paste prompt when Pesto opens, set Paste from Other Apps to Allow in " +
                        "\(os) Settings."
                )
            }
        }
    }

    /// A switch, not a menu: iOS 27 adds Ask Siri to every menu and offers no way to leave it out.
    private var cardTapRow: some View {
        let row = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
        return row {
            Text("When you tap a clip")
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityHidden(true)
            Picker("When you tap a clip", selection: cardTapChoice) {
                Text("Copy").tag(CardTapAction.copy)
                Text("Open").tag(CardTapAction.open)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .accessibilityIdentifier(MobileAccessibilityID.cardTapPicker)
        }
    }

    private var cardTapChoice: Binding<CardTapAction> {
        Binding(get: { CardTapAction(stored: cardTapActionRaw) }, set: { cardTapActionRaw = $0.rawValue })
    }

    private var manualCollections: [Pinboard] {
        collections.filter { !$0.isSmart }
    }

    private var defaultPasteBinding: Binding<String> {
        Binding(
            get: {
                guard let id = UUID(uuidString: defaultPasteCollectionID),
                      manualCollections.contains(where: { $0.id == id }) else { return "" }
                return id.uuidString
            },
            set: { defaultPasteCollectionID = $0 }
        )
    }

    private var retentionDaysChoice: Binding<Int> {
        Binding(get: { retentionDays }, set: { ask(.age, days: $0, maxItems: retentionMaxItems) })
    }

    private var retentionMaxItemsChoice: Binding<Int> {
        Binding(get: { retentionMaxItems }, set: { ask(.count, days: retentionDays, maxItems: $0) })
    }

    private func ask(_ limit: PendingRetention.Limit, days: Int, maxItems: Int) {
        Task {
            let count = await appState.clipsLeaving(days: days, maxItems: maxItems)
            let change = PendingRetention(limit: limit, days: days, maxItems: maxItems, count: count)
            if count > 0 { pendingRetention = change } else { apply(change) }
        }
    }

    private func apply(_ change: PendingRetention) {
        retentionDays = change.days
        retentionMaxItems = change.maxItems
        Task { await appState.pruneHistory() }
    }

    /// The question belongs to the picker that raised it, so on an iPad its bubble points there.
    private func confirmation(_ limit: PendingRetention.Limit) -> some ViewModifier {
        RetentionConfirmation(
            change: pendingRetention.flatMap { $0.limit == limit ? $0 : nil },
            keepsCollections: !manualCollections.isEmpty, delete: apply, cancel: { pendingRetention = nil }
        )
    }
}

struct PendingRetention {
    enum Limit {
        case age, count
    }

    let limit: Limit
    let days: Int
    let maxItems: Int
    let count: Int
}

/// iOS may put the question away, and with it `change`, before it runs the button, so the button is given the change it
/// was drawn for.
struct RetentionConfirmation: ViewModifier {
    let change: PendingRetention?
    let keepsCollections: Bool
    let delete: (PendingRetention) -> Void
    let cancel: () -> Void

    func body(content: Content) -> some View {
        content.presentsInSettings(change != nil).confirmationDialog(
            String(localized: "Delete \(change?.count ?? 0) clips?"),
            isPresented: Binding(get: { change != nil }, set: { if !$0 { cancel() } }), titleVisibility: .visible,
            presenting: change
        ) { change in
            Button("Delete", role: .destructive) { delete(change) }
        } message: { _ in
            Text(
                keepsCollections
                    ? "Clips past the new limit are deleted now. Pinned clips and clips in collections stay. " +
                    "It can\u{2019}t be undone."
                    : "Clips past the new limit are deleted now. Pinned clips stay. It can\u{2019}t be undone."
            )
        }
    }
}
