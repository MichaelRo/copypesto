// SPDX-License-Identifier: MIT
import Combine
import PestoCore
import SwiftUI

/// Settings → Privacy → Learned from your choices (ADR 0090): the switch, what Treat as Secret, Not a Secret and Mark
/// as Sensitive taught on this Mac, Forget per rule and Forget All. A text is never shown, only the app it came from.
struct LearnedRulesSettings: View {
    @Environment(AppState.self) private var appState: AppState
    @AppStorage(Setting.learnsFromChoices) private var learnsFromChoices: Bool
    @State private var rows: [LearnedRuleRow] = []
    @State private var confirmsForgettingAll = false
    @Environment(\.colorSchemeContrast) private var contrast

    /// A snapshot names its own store, calendar and day; the app uses the storage service's.
    var storeOverride: LearnedRuleStore?
    var calendar: Calendar = .current
    var now: @MainActor () -> Date = { Date() }

    private var store: LearnedRuleStore {
        storeOverride ?? appState.storageService?.learnedRules ?? .shared
    }

    var body: some View {
        Section {
            Toggle("Learn from my choices", isOn: $learnsFromChoices)
            if rows.isEmpty {
                Text("Nothing learned yet.").pestoCaption()
            } else {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(rows) { row in
                            ruleRow(row)
                        }
                    }
                    .padding(.vertical, 2)
                }
                .frame(height: min(CGFloat(rows.count) * 42, 140))
                if !learnsFromChoices {
                    Text("Kept, but not used while learning is off.").pestoCaption()
                }
            }
        } header: {
            HStack {
                Text("Learned from your choices").settingsRow("Learned from your choices")
                Spacer()
                if !rows.isEmpty {
                    Button("Forget All\u{2026}") { confirmsForgettingAll = true }
                        .controlSize(.small)
                        .accessibilityIdentifier(AccessibilityID.forgetAllLearnedRules)
                }
            }
        } footer: {
            HStack(spacing: 6) {
                Text("On this Mac only. To never keep copies from an app, use App exclusions.")
                    .pestoCaption()
                InfoPopoverButton("About learned choices", verbatimMessage: footer)
            }
        }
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
        HStack(spacing: 8) {
            Image(systemName: row.isAboutSite ? "globe" : "text.alignleft")
                .foregroundStyle(AdaptiveContrast.quiet(contrast))
                .frame(width: 16)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text("\(row.subject) \u{00B7} \(row.effect)").lineLimit(1).truncationMode(.middle)
                Text(row.detail).pestoCaption().lineLimit(1)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(row.accessibilityLabel)
            Spacer()
            Button("Forget") {
                store.forget(ids: [row.id])
                reload()
            }
            .controlSize(.small)
            .accessibilityLabel(String(localized: "Forget \(row.subject), \(row.effect)"))
            .accessibilityIdentifier(AccessibilityID.forgetLearnedRule(row.id))
        }
    }

    private var footer: String {
        String(
            localized: """
            Mark as Sensitive on a link covers that site from then on; Mark as Not Sensitive shows it again, \
            unless the site is on Pesto\u{2019}s own list. Treat as Secret hides that exact text whenever you copy \
            it again, and Not a Secret shows it. Card numbers, keys, tokens and passwords from a password manager \
            are always hidden. Nothing learned stops Pesto from keeping a copy, and nothing leaves this Mac: it \
            is not synced or backed up. Clear Everything forgets it too.
            """
        )
    }

    private func reload() {
        rows = LearnedRuleRow.rows(of: store.all(), now: now(), calendar: calendar)
    }
}
