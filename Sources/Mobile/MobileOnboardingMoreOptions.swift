// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// The iOS welcome's More Options sheet: the secondary setup choices from `SetupReview.setupChoices` (Universal
/// Clipboard and clip retention), mirroring Mac's `OnboardingMoreOptions` in a native iOS form sheet (ADR 0012).
struct MobileOnboardingMoreOptions: View {
    @Environment(MobileAppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.pestoAccent) private var accent
    @AppStorage(Setting.retentionDays) private var retentionDays: Int
    @AppStorage(Setting.retentionMaxItems) private var retentionMaxItems: Int
    @State private var pendingRetention: PendingRetention?
    @State private var retentionCheckTask: Task<Void, Never>?

    private var choices: [SetupChoice] {
        SetupReview.setupChoices(for: MobileSetupText.isPad ? .iPad : .iPhone)
    }

    var body: some View {
        NavigationStack {
            Form {
                ForEach(choices, id: \.self) { choice in
                    section(for: choice)
                }
            }
            .navigationTitle("More Options")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .keyboardShortcut(.cancelAction)
                        .accessibilityIdentifier(MobileAccessibilityID.welcomeMoreOptionsDone)
                }
            }
            .tint(accent)
            .settingsGround()
            .onDisappear { retentionCheckTask?.cancel() }
        }
        .presentationDetents([.medium, .large])
    }

    @ViewBuilder
    private func section(for choice: SetupChoice) -> some View {
        switch choice {
        case .remoteCopies:
            Section {
                KeepRemoteCopiesToggle()
            } footer: {
                Text(MobileSetupText.caption(.remoteCopies))
            }
        case .retention:
            Section {
                Picker("Keep clips for", selection: retentionChoice) {
                    ForEach(RetentionChoices.ageDays, id: \.self) { Text(RetentionChoices.ageLabel($0)).tag($0) }
                    if !RetentionChoices.isPresetAge(retentionDays) {
                        Text(String(localized: "Custom (\(retentionDays) days)")).tag(retentionDays)
                    }
                }
                .tint(accent)
                .id(accent)
                .accessibilityIdentifier(MobileAccessibilityID.retentionAgePicker)
                .modifier(RetentionConfirmation(
                    change: pendingRetention,
                    keepsCollections: true,
                    delete: applyRetention,
                    cancel: { pendingRetention = nil }
                ))
            } footer: {
                Text(MobileSetupText.caption(.retention))
            }
        default:
            EmptyView()
        }
    }

    private var retentionChoice: Binding<Int> {
        Binding(get: { retentionDays }, set: { days in
            retentionCheckTask?.cancel()
            retentionCheckTask = Task {
                let count = await appState.clipsLeaving(days: days, maxItems: retentionMaxItems)
                guard !Task.isCancelled else { return }
                let change = PendingRetention(limit: .age, days: days, maxItems: retentionMaxItems, count: count)
                if count > 0 { pendingRetention = change } else { applyRetention(change) }
            }
        })
    }

    private func applyRetention(_ change: PendingRetention) {
        pendingRetention = nil
        retentionDays = change.days
        Task { await appState.pruneHistory() }
    }
}
