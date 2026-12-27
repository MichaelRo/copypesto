// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import SwiftUI

/// Adds a site or an app to what Pesto covers, by hand (ADR 0003). A site is a host name; an app is chosen from the
/// apps running now or typed as a bundle ID. Both only cover more: nothing here drops a copy.
struct LearnedRuleAddSheet: View {
    private enum Kind: String, CaseIterable {
        case site = "Site"
        case app = "App"
    }

    let store: LearnedRuleStore
    let onAdded: (_ addedSite: String?) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var kind = Kind.site
    @State private var site = ""
    @State private var chosenBundleID = ""
    @State private var bundleID = ""
    @State private var apps: [RunningApp] = []

    struct RunningApp: Hashable {
        let bundleID: String
        let name: String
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
        VStack(alignment: .leading, spacing: 12) {
            Text("Add Rule").font(.headline)
            Picker("Cover", selection: $kind) {
                ForEach(Kind.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier(AccessibilityID.learnedRuleKind)
            switch kind {
            case .site:
                TextField("Site, such as example.com", text: $site)
                    .onSubmit(add)
                    .accessibilityIdentifier(AccessibilityID.learnedRuleSite)
                Text("""
                Links from this site — including ones already in your history — and new pictures from it are \
                covered. Pesto still keeps them.
                """)
                .pestoCaption()
            case .app:
                Picker("App", selection: $chosenBundleID) {
                    Text("Choose an App").tag("")
                    ForEach(apps, id: \.self) { Text($0.name).tag($0.bundleID) }
                }
                .accessibilityIdentifier(AccessibilityID.learnedRuleApp)
                TextField("Or a bundle ID, such as com.example.app", text: $bundleID)
                    .onSubmit(add)
                    .accessibilityIdentifier(AccessibilityID.learnedRuleBundleID)
                Text("New copies from this app arrive covered. Pesto still keeps them.").pestoCaption()
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Add") { add() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canAdd)
                    .accessibilityIdentifier(AccessibilityID.learnedRuleAddConfirm)
            }
        }
        .padding(20)
        .frame(width: 380)
        .onAppear { apps = Self.runningApps() }
    }

    private func add() {
        guard canAdd else { return }
        var addedSite: String?
        switch kind {
        case .site:
            if store.coverSite(site) {
                addedSite = LearnedSensitivityJudge.siteKey(from: site)
            }
        case .app:
            let id = resolvedBundleID
            let name = apps.first { $0.bundleID == id }?.name
            store.coverApp(bundleID: id, name: name)
        }
        onAdded(addedSite)
        dismiss()
    }

    private static func runningApps() -> [RunningApp] {
        let own = Bundle.main.bundleIdentifier
        let found = NSWorkspace.shared.runningApplications.compactMap { app -> RunningApp? in
            guard app.activationPolicy == .regular, let id = app.bundleIdentifier, id != own,
                  let name = app.localizedName else { return nil }
            return RunningApp(bundleID: id, name: name)
        }
        return Array(Set(found)).sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}
