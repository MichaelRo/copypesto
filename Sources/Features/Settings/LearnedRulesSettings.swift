// SPDX-License-Identifier: MIT
import Combine
import PestoCore
import SwiftUI

/// Settings → Privacy → Learned from your choices (ADR 0003): the switch, what Treat as Secret, Not a Secret and Mark
/// as Sensitive taught on this Mac, Forget per rule and Forget All, and a site or an app added by hand (ADR 0003). A
/// text rule shows only the app it came from; Show reads the text from the live history after Touch ID or the
/// password, and Hide, a cover, or closing Settings puts it away.
struct LearnedRulesSettings: View {
    @Environment(AppState.self) private var appState: AppState
    @AppStorage(Setting.learnsFromChoices) private var learnsFromChoices: Bool
    @AppStorage(Setting.screenSharingPrivacy) private var screenSharingPrivacy: Bool
    @State private var rows: [LearnedRuleRow] = []
    @State private var confirmsForgettingAll = false
    @State private var peeked = LearnedRulePeeks()
    @State private var addsRule = false
    @State private var siteCoverNotice: String?
    @Environment(\.colorSchemeContrast) private var contrast

    /// A snapshot names its own store, calendar and day; the app uses the storage service's.
    var storeOverride: LearnedRuleStore?
    var calendar: Calendar = .current
    var now: @MainActor () -> Date = { Date() }

    private var peek: LearnedRulePeek? {
        appState.storageService?.learnedRulePeek()
    }

    private var store: LearnedRuleStore {
        storeOverride ?? appState.storageService?.learnedRules ?? .shared
    }

    var body: some View {
        Section {
            Toggle("Learn from my choices", isOn: $learnsFromChoices)
            Button("Add Rule\u{2026}") { addsRule = true }
                .controlSize(.small)
                .disabled(!learnsFromChoices)
                .accessibilityIdentifier(AccessibilityID.addLearnedRule)
            if let siteCoverNotice {
                Text(siteCoverNotice).pestoCaption()
            }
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
                .frame(height: peeked.isEmpty ? min(CGFloat(rows.count) * 42, 140) : 240)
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
        .sheet(isPresented: $addsRule) {
            LearnedRuleAddSheet(store: store) { addedSite in
                reload()
                guard let site = addedSite, let service = appState.unlockedStorage else { return }
                Task {
                    let coveredIDs = await (try? service.coverExistingClips(matchingSite: site)) ?? []
                    for id in coveredIDs {
                        appState.revealedCoverIDs.remove(id)
                    }
                    if !coveredIDs.isEmpty {
                        siteCoverNotice = String(localized: "Covered \(coveredIDs.count) existing clips from \(site).")
                    } else {
                        siteCoverNotice = String(localized: "Added \(site). No existing clips matched.")
                    }
                }
            }
        }
        .onAppear(perform: reload)
        .onDisappear { peeked.hideAll() }
        .onChange(of: appState.isHistoryLocked) { _, locked in
            if locked { peeked.hideAll() }
        }
        .onChange(of: appState.isContentCovered(screenSharingPrivacy: screenSharingPrivacy)) { _, covered in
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
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Image(systemName: row.symbolName)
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
                if row.textHash != nil, let peek, peek.canAuthenticate { showButton(row) }
                Button("Forget") {
                    store.forget(ids: [row.id])
                    peeked.hide(row.id)
                    reload()
                }
                .controlSize(.small)
                .accessibilityLabel(String(localized: "Forget \(row.subject), \(row.effect)"))
                .accessibilityIdentifier(AccessibilityID.forgetLearnedRule(row.id))
            }
            if let result = peeked[row.id] { peekedBody(result, row: row) }
        }
    }

    @ViewBuilder
    private func showButton(_ row: LearnedRuleRow) -> some View {
        if peeked[row.id] == nil {
            Button("Show") { show(row) }
                .controlSize(.small)
                .accessibilityLabel(String(localized: "Show the text behind \(row.subject), \(row.effect)"))
                .accessibilityIdentifier(AccessibilityID.showLearnedRule(row.id))
        } else {
            Button("Hide") { peeked.hide(row.id) }
                .controlSize(.small)
                .accessibilityIdentifier(AccessibilityID.showLearnedRule(row.id))
        }
    }

    @ViewBuilder
    private func peekedBody(_ result: LearnedRulePeeks.Peeked, row: LearnedRuleRow) -> some View {
        switch result {
        case let .text(text, clipID):
            VStack(alignment: .leading, spacing: 4) {
                Text(text)
                    .font(.callout.monospaced())
                    .lineLimit(6)
                    .textSelection(.disabled)
                    .accessibilityIdentifier(AccessibilityID.learnedRuleText(row.id))
                Button("Show in History") { appState.showClipInShelf?(clipID) }
                    .controlSize(.small)
                    .accessibilityIdentifier(AccessibilityID.showLearnedRuleInHistory(row.id))
            }
            .padding(.leading, 24)
        case .notInHistory:
            Text("Not in your history now.")
                .pestoCaption()
                .padding(.leading, 24)
                .accessibilityIdentifier(AccessibilityID.learnedRuleText(row.id))
        }
    }

    /// Touch ID or the password first, through the one authentication window (ADR 0003); the text is read from the live
    /// history, never from the rule.
    private func show(_ row: LearnedRuleRow) {
        guard let hash = row.textHash, let peek, !appState.isHistoryLockedNow() else { return }
        Task {
            let outcome = await peek.show(contentHash: hash)
            peeked.record(outcome, for: row.id, historyLocked: appState.isHistoryLocked)
        }
    }

    private var footer: String {
        String(
            localized: """
            Mark as Sensitive on a link covers that site from then on; Mark as Not Sensitive shows it again, \
            unless the site is on Pesto\u{2019}s own list. Treat as Secret hides that exact text whenever you copy \
            it again, and Not a Secret shows it. Always Cover Clips from an App covers each new copy from that app, \
            and Add Rule lets you type a site or choose an app. Card numbers, keys, tokens and passwords from a \
            password manager are always hidden. Nothing learned stops Pesto from keeping a copy, and nothing leaves \
            this Mac: it is not synced or backed up. Clear Everything forgets it too.
            """
        )
    }

    private func reload() {
        rows = LearnedRuleRow.rows(of: store.all(), now: now(), calendar: calendar)
        let live = Set(rows.map(\.id))
        peeked.keep(only: live)
    }
}
