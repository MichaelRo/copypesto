// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// What the history amounts to, at the top of Data: how many clips, how much disk, how old the oldest is. Counts and
/// sizes only, so it needs no unlock. Backup state is not here: the chips and the Backup card say it (ADR 0012).
struct DataStatStrip: View {
    @Environment(AppState.self) private var appState: AppState
    @State private var snapshot: PrivacySnapshot?

    static let statIDs = ["clips", "disk", "oldest"]

    var body: some View {
        SettingsStatStrip(stats: [
            SettingsStat(id: "clips", value: clipsText, label: "Clips"),
            SettingsStat(id: "disk", value: snapshot.map { Self.sizeText($0.totalBytes) } ?? "…", label: "On disk"),
            SettingsStat(id: "oldest", value: oldestText, label: "Oldest clip")
        ])
        .task { await refresh() }
    }

    private var clipsText: String {
        snapshot.map { "\($0.clipCount.formatted())" } ?? "…"
    }

    private var oldestText: String {
        guard let snapshot else { return "…" }
        return snapshot.oldest.map { $0.formatted(date: .abbreviated, time: .omitted) } ?? "None"
    }

    private static func sizeText(_ bytes: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }

    private func refresh() async {
        snapshot = await appState.privacySnapshot?()
    }
}
