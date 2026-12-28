// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// Adds a site or an app to what Pesto covers, by hand (ADR 0003). A site is a host name; an app is picked from the
/// apps clips came from on this device (`SourceAppCatalogStore`) or typed as a bundle ID.
struct LearnedRuleAddSheet: View {
    private enum Kind: String, CaseIterable {
        case site = "Site"
        case app = "App"
    }

    let store: LearnedRuleStore
    let onAdded: () -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(MobileAppState.self) private var appState
    @State private var kind = Kind.site
    @State private var site = ""
    @State private var chosenBundleID = ""
    @State private var bundleID = ""

    private var knownApps: [SyncAppCatalog.Entry] {
        appState.sourceApps.knownEntries
    }

    private var resolvedBundleID: String {
        let typed = bundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        return typed.isEmpty ? chosenBundleID : typed
    }

    private var canAdd: Bool {
        switch kind {
        case .site: LearnedSensitivityJudge.siteKey(from: site) != nil
        case .app: !resolvedBundleID.isEmpty && !resolvedBundleID.contains(" ")
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Picker("Cover", selection: $kind) {
                    ForEach(Kind.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                switch kind {
                case .site:
                    Section {
                        TextField("Site, such as example.com", text: $site)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.URL)
                            .accessibilityIdentifier(MobileAccessibilityID.learnedRuleSite)
                    } footer: {
                        Text("""
                        Links from this site — including ones already in your history — \
                        and new pictures from it are covered. Pesto still keeps them.
                        """)
                    }
                case .app:
                    Section {
                        if !knownApps.isEmpty {
                            Picker("App", selection: $chosenBundleID) {
                                Text("Choose an App").tag("")
                                ForEach(knownApps, id: \.bundleID) { Text($0.name).tag($0.bundleID) }
                            }
                        }
                        TextField("Bundle ID, such as com.example.app", text: $bundleID)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .accessibilityIdentifier(MobileAccessibilityID.learnedRuleBundleID)
                    } footer: {
                        Text("New copies from this app arrive covered. Pesto still keeps them.")
                    }
                }
            }
            .navigationTitle("Add Rule")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") { add() }
                        .disabled(!canAdd)
                        .accessibilityIdentifier(MobileAccessibilityID.learnedRuleAddConfirm)
                }
            }
        }
    }

    private func add() {
        switch kind {
        case .site:
            store.coverSite(site)
            let addedSite = site
            Task { await appState.coverExistingClips(matchingSite: addedSite) }
        case .app:
            let id = resolvedBundleID
            store.coverApp(bundleID: id, name: knownApps.first { $0.bundleID == id }?.name)
        }
        onAdded()
        dismiss()
    }
}
