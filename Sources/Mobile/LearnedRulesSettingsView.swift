// SPDX-License-Identifier: MIT
import Combine
import PestoCore
import SwiftUI

/// Settings → Privacy → Learned from Your Choices (ADR 0090): the switch, what Treat as Secret, Not a Secret and Mark
/// as Sensitive taught on this device, Forget per rule (swipe or the button) and Forget All. A text is never shown,
/// only the app it came from.
struct LearnedRulesSettingsView: View {
    @Environment(MobileAppState.self) private var appState
    @AppStorage(Setting.learnsFromChoices) private var learnsFromChoices: Bool
    @State private var rows: [LearnedRuleRow] = []
    @State private var confirmsForgettingAll = false

    private var store: LearnedRuleStore {
        appState.storageService?.learnedRules ?? .shared
    }

    var body: some View {
        Form {
            Section {
                Toggle("Learn from my choices", isOn: $learnsFromChoices)
                    .accessibilityIdentifier(MobileAccessibilityID.learnsFromChoicesToggle)
            } footer: {
                Text(
                    "Treat as Secret, Not a Secret and Mark as Sensitive teach Pesto about that text or site, on " +
                        "this device only. Card numbers, keys and tokens are always hidden."
                )
            }
            Section {
                if rows.isEmpty {
                    Text("Nothing learned yet.").foregroundStyle(.secondary)
                }
                ForEach(rows) { row in
                    ruleRow(row)
                }
                .onDelete { offsets in
                    store.forget(ids: Set(offsets.map { rows[$0].id }))
                    reload()
                }
            } header: {
                Text("Learned")
            } footer: {
                if !rows.isEmpty, !learnsFromChoices {
                    Text("Kept, but not used while learning is off.")
                }
            }
            if !rows.isEmpty {
                Section {
                    Button("Forget All", role: .destructive) { confirmsForgettingAll = true }
                        .accessibilityIdentifier(MobileAccessibilityID.forgetAllLearnedRules)
                }
            }
        }
        .navigationTitle("Learned from Your Choices")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(
            "Forget everything Pesto learned?", isPresented: $confirmsForgettingAll, titleVisibility: .visible
        ) {
            Button("Forget All", role: .destructive) {
                store.reset()
                reload()
            }
        } message: {
            Text("Clips keep how they look now. New copies are judged by the scan and the filter alone.")
        }
        .onAppear(perform: reload)
        .onReceive(learnedRulesChanged) { _ in reload() }
    }

    /// Posted from the storage actor's thread when a choice teaches or Undo forgets.
    private var learnedRulesChanged: AnyPublisher<Notification, Never> {
        NotificationCenter.default.publisher(for: LearnedRuleStore.didChange)
            .receive(on: RunLoop.main)
            .eraseToAnyPublisher()
    }

    private func ruleRow(_ row: LearnedRuleRow) -> some View {
        HStack(spacing: 12) {
            Image(systemName: row.isAboutSite ? "globe" : "text.alignleft")
                .foregroundStyle(.secondary)
                .frame(width: 22)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(row.subject) \u{00B7} \(row.effect)").lineLimit(1).truncationMode(.middle)
                Text(row.detail).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(row.accessibilityLabel)
            Spacer()
            Button("Forget") {
                store.forget(ids: [row.id])
                reload()
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(String(localized: "Forget \(row.subject), \(row.effect)"))
        }
    }

    private func reload() {
        rows = LearnedRuleRow.rows(of: store.all())
    }
}
