// SPDX-License-Identifier: MIT
import Combine
import PestoCore
import SwiftUI

/// Settings → Privacy → Learned from Your Choices (ADR 0003): the switch, what Treat as Secret, Not a Secret and Mark
/// as Sensitive taught on this device, Forget per rule (swipe or the button) and Forget All. A text rule's text is
/// shown only through Show, after Face ID, Touch ID or the passcode, read from the live history and dropped by the
/// History Lock (ADR 0003).
struct LearnedRulesSettingsView: View {
    @Environment(MobileAppState.self) private var appState
    @AppStorage(Setting.learnsFromChoices) private var learnsFromChoices: Bool
    @State private var rows: [LearnedRuleRow] = []
    @State private var confirmsForgettingAll = false
    @State private var peeked = LearnedRulePeeks()
    @State private var addsRule = false
    @Environment(LibraryModel.self) private var library

    private var peek: LearnedRulePeek? {
        appState.storageService?.learnedRulePeek()
    }

    private var store: LearnedRuleStore {
        appState.storageService?.learnedRules ?? .shared
    }

    var body: some View {
        Form {
            Section {
                Toggle("Learn from my choices", isOn: $learnsFromChoices)
                    .accessibilityIdentifier(MobileAccessibilityID.learnsFromChoicesToggle)
                Button("Add Rule\u{2026}") { addsRule = true }
                    .disabled(!learnsFromChoices)
                    .accessibilityIdentifier(MobileAccessibilityID.addLearnedRule)
            } footer: {
                Text(
                    "Treat as Secret, Not a Secret and Mark as Sensitive teach Pesto about that text or site, and " +
                        "Always Cover Clips from an App covers each new copy from it, on this device only. Card " +
                        "numbers, keys and tokens are always hidden."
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
        .presentsInSettings(confirmsForgettingAll || addsRule)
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
        .sheet(isPresented: $addsRule) {
            LearnedRuleAddSheet(store: store) { reload() }
        }
        .onAppear(perform: reload)
        .onDisappear { peeked.hideAll() }
        .onChange(of: appState.isHistoryLocked) { _, locked in
            if locked { peeked.hideAll() }
        }
        .onChange(of: appState.secretReveal.isContentCovered) { _, covered in
            if covered { peeked.hideAll() }
        }
        .onReceive(learnedRulesChanged) { _ in reload() }
    }

    /// Posted from the storage actor's thread when a choice teaches or Undo forgets.
    private var learnedRulesChanged: AnyPublisher<Notification, Never> {
        NotificationCenter.default.publisher(for: LearnedRuleStore.didChange)
            .receive(on: RunLoop.main)
            .eraseToAnyPublisher()
    }

    private func ruleRow(_ row: LearnedRuleRow) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 12) {
                Image(systemName: row.symbolName)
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
                if row.textHash != nil, let peek, peek.canAuthenticate {
                    Button(peeked[row.id] == nil ? "Show" : "Hide") {
                        if peeked[row.id] == nil { show(row) } else { peeked.hide(row.id) }
                    }
                    .buttonStyle(.borderless)
                    .accessibilityIdentifier(MobileAccessibilityID.showLearnedRule(row.id))
                }
                Button("Forget") {
                    store.forget(ids: [row.id])
                    peeked.hide(row.id)
                    reload()
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(String(localized: "Forget \(row.subject), \(row.effect)"))
            }
            if let result = peeked[row.id] { peekedBody(result, row: row) }
        }
    }

    @ViewBuilder
    private func peekedBody(_ result: LearnedRulePeeks.Peeked, row: LearnedRuleRow) -> some View {
        switch result {
        case let .text(text, clipID):
            VStack(alignment: .leading, spacing: 6) {
                Text(text)
                    .font(.callout.monospaced())
                    .lineLimit(8)
                    .textSelection(.disabled)
                    .accessibilityIdentifier(MobileAccessibilityID.learnedRuleText(row.id))
                Button("Show in History") {
                    peeked.hideAll()
                    library.showsSettings = false
                    library.open(clipID)
                }
                .buttonStyle(.borderless)
            }
            .padding(.leading, 34)
        case .notInHistory:
            Text("Not in your history now.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding(.leading, 34)
                .accessibilityIdentifier(MobileAccessibilityID.learnedRuleText(row.id))
        }
    }

    /// Face ID, Touch ID or the passcode first, through the one authentication window (ADR 0003); the text is read from
    /// the live history, never from the rule.
    private func show(_ row: LearnedRuleRow) {
        guard let hash = row.textHash, let peek, !appState.isHistoryLockedNow() else { return }
        Task {
            let outcome = await peek.show(contentHash: hash)
            peeked.record(outcome, for: row.id, historyLocked: appState.isHistoryLocked)
        }
    }

    private func reload() {
        rows = LearnedRuleRow.rows(of: store.all())
        let live = Set(rows.map(\.id))
        peeked.keep(only: live)
    }
}
