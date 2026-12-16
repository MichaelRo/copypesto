// SPDX-License-Identifier: MIT
import AuthenticationServices
import PestoCore
import SwiftUI

/// Review Your Setup on iPhone and iPad (ADR 0125), pushed inside Settings so Set Up… opens the existing pages. The
/// rows are computed once when the page opens, so nothing moves while the person looks.
struct MobileSetupReviewView: View {
    @Environment(MobileAppState.self) private var appState
    @Environment(\.pestoAccent) private var accent
    @State private var review: SetupReview?
    @State private var resolved: Set<SetupChoice> = []
    @State private var keyboardIsSetUp = false
    @State private var showsQuickInsertSetup = false
    @State private var biometry = DeviceAuthenticationWords.biometry()
    @AppStorage(Setting.addsCopiesOnOpen) private var addsCopiesOnOpen: Bool
    @AppStorage(Setting.linkPreviews) private var linkPreviews: Bool
    @AppStorage(Setting.keepsRemoteCopies) private var keepsRemoteCopies: Bool
    @AppStorage(Setting.biometricLockEnabled) private var lockEnabled: Bool
    @AppStorage(Setting.keyboardCapture) private var keyboardCapture: String
    @AppStorage(Setting.retentionDays) private var retentionDays: Int
    @AppStorage(Setting.syncEnabled) private var syncEnabled: Bool
    private var lastBackup: Date? {
        AppDefaults.store.hasValue(for: Setting.lastManualBackup)
            ? AppDefaults.store.value(for: Setting.lastManualBackup) : nil
    }

    var body: some View {
        List {
            if let review {
                if review.worthALook.isEmpty {
                    Section {
                        Label(
                            "You\u{2019}re all set. Nothing needs a look right now.",
                            systemImage: "checkmark.circle.fill"
                        )
                        .accessibilityIdentifier(MobileAccessibilityID.setupReviewAllSet)
                    }
                } else {
                    Section("Worth a look") {
                        ForEach(review.worthALook, id: \.choice) { row(for: $0, isTop: true) }
                    }
                    .accessibilityIdentifier(MobileAccessibilityID.setupReviewWorthALook)
                }
                ForEach(review.sections, id: \.section) { group in
                    Section(MobileSetupText.sectionTitle(group.section)) {
                        ForEach(group.rows, id: \.choice) { row(for: $0, isTop: false) }
                    }
                }
            }
        }
        .navigationTitle("Review Your Setup")
        .tint(accent)
        .task { await load() }
        .onDisappear { close() }
        .onChange(of: addsCopiesOnOpen) { _, on in mark(.addCopiesOnOpen, on) }
        .onChange(of: linkPreviews) { _, on in mark(.linkPreviews, on) }
        .onChange(of: keepsRemoteCopies) { _, on in mark(.remoteCopies, on) }
        .sheet(isPresented: $showsQuickInsertSetup) { QuickInsertSetupSheet() }
        .accessibilityIdentifier(MobileAccessibilityID.setupReview)
    }

    private func load() async {
        guard review == nil else { return }
        let state = await ASCredentialIdentityStore.shared.state()
        keyboardIsSetUp = state.isEnabled || UITextInputMode.activeInputModes.contains { mode in
            (mode.value(forKey: "identifier") as? String)?.contains("net.copypesto.pesto") == true
        }
        var facts = SetupFacts()
        facts.linkPreviews = linkPreviews
        facts.keepsRemoteCopies = keepsRemoteCopies
        facts.addsCopiesOnOpen = addsCopiesOnOpen
        if case .blocked = appState.automaticCaptureStatus { facts.addCopiesBlocked = true }
        facts.keyboardIsSetUp = keyboardIsSetUp
        facts.backupIsSetUp = lastBackup.map { Date.now.timeIntervalSince($0) < 30 * 86_400 } ?? false
        facts.contentIsHidden = appState.historyLock.isLocked
        if !facts.contentIsHidden, let counts = try? await appState.storageService?.setupReviewCounts() {
            facts.pinnedAndSnippets = counts.pinned
            facts.linksCopied = counts.linksCopied
        }
        review = SetupReview(
            platform: MobileSetupText.isPad ? .iPad : .iPhone, facts: facts, evidence: UsageEvidenceStore().evidence
        )
    }

    private func close() {
        guard let review else { return }
        let store = UsageEvidenceStore()
        for choice in review.choicesToMarkSeen(resolved: resolved) {
            store.markSeen(choice.rawValue)
        }
    }

    private func mark(_ choice: SetupChoice, _ on: Bool) {
        if on { resolved.insert(choice) } else { resolved.remove(choice) }
    }

    private func row(for row: SetupRow, isTop _: Bool) -> some View {
        Group {
            switch row.choice {
            case .addCopiesOnOpen: toggle(row, $addsCopiesOnOpen)
            case .linkPreviews: toggle(row, $linkPreviews)
            case .remoteCopies: toggle(row, $keepsRemoteCopies)
            case .keyboardSavesAutomatically: toggle(row, keyboardSavesBinding)
            case .historyLock:
                toggle(row, lockBinding).disabled(!lockEnabled && !appState.historyLock.canAuthenticate)
            case .keyboardAndAutoFill:
                status(row, value: keyboardIsSetUp ? String(localized: "On") : String(localized: "Not set up")) {
                    if !keyboardIsSetUp {
                        Button("Set Up\u{2026}") { showsQuickInsertSetup = true }
                    }
                }
            case .sync: link(row, value: syncEnabled ? String(localized: "On") : String(localized: "Off"), to: .sync)
            case .backup: link(row, value: backupValue, to: .backup)
            case .retention:
                status(row, value: RetentionChoices.ageLabel(retentionDays)) { EmptyView() }
            default: EmptyView()
            }
        }
        .accessibilityIdentifier(MobileAccessibilityID.setupChoice(row.choice.rawValue))
    }

    private var backupValue: String {
        guard let lastBackup else { return String(localized: "Last backup: never") }
        return String(localized: "Last backup: \(lastBackup.formatted(.relative(presentation: .named)))")
    }

    private func text(_ row: SetupRow) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(MobileSetupText.title(row.choice, lockTitle: DeviceAuthenticationWords.lockToggleTitle(for: biometry)))
            Text(MobileSetupText.caption(row.choice))
                .font(.footnote)
                .foregroundStyle(.secondary)
            if let note = noteText(row) {
                Text(note).font(.footnote.weight(.medium))
            }
        }
    }

    private func noteText(_ row: SetupRow) -> String? {
        if resolved.contains(row.choice) { return String(localized: "Turned on.") }
        switch row.note {
        case let .evidence(evidence): return MobileSetupText.evidence(evidence)
        case let .attention(attention): return MobileSetupText.attention(attention)
        case .none, .recommendedOn: return nil
        }
    }

    private func toggle(_ row: SetupRow, _ isOn: Binding<Bool>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: isOn) { text(row) }
            if case .attention(.addCopiesBlocked) = row.note,
               let url = URL(string: UIApplication.openSettingsURLString)
            {
                Button("Open iOS Settings\u{2026}") { UIApplication.shared.open(url) }
                    .frame(minHeight: 44)
            }
        }
    }

    private func status(_ row: SetupRow, value: String, @ViewBuilder action: () -> some View) -> some View {
        HStack {
            text(row)
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 6) {
                Text(value).foregroundStyle(.secondary)
                action()
            }
        }
    }

    private func link(_ row: SetupRow, value: String, to destination: LibraryModel.SettingsDestination) -> some View {
        NavigationLink(value: destination) {
            HStack {
                text(row)
                Spacer(minLength: 8)
                Text(value).foregroundStyle(.secondary)
            }
        }
    }

    private var keyboardSavesBinding: Binding<Bool> {
        Binding(
            get: { KeyboardCaptureMode(stored: keyboardCapture) == .automatic },
            set: {
                keyboardCapture = ($0 ? KeyboardCaptureMode.automatic : .off).rawValue
                appState.writeQuickInsert()
            }
        )
    }

    private var lockBinding: Binding<Bool> {
        Binding(get: { lockEnabled }, set: { wantsOn in
            Task {
                if wantsOn { _ = await appState.turnOnHistoryLock() } else { _ = await appState.turnOffHistoryLock() }
            }
        })
    }
}
