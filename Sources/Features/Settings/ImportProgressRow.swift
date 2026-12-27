// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// How far a running import is, with Cancel, in place of the Import menu.
struct ImportProgressRow: View {
    @Environment(AppState.self) private var appState: AppState

    var body: some View {
        if let progress = appState.libraryImport.progress {
            HStack(spacing: 8) {
                ProgressView(value: Double(progress.done), total: Double(max(progress.total, 1)))
                    .frame(width: 90)
                    .accessibilityHidden(true)
                Text(label(progress))
                    .pestoCaption()
                    .monospacedDigit()
                    .accessibilityIdentifier(AccessibilityID.importProgress)
                Button("Cancel") { appState.libraryImport.stop() }
                    .controlSize(.small)
                    .disabled(appState.libraryImport.isStopping)
                    .accessibilityLabel("Cancel Import")
                    .accessibilityIdentifier(AccessibilityID.importProgressCancel)
            }
        }
    }

    private func label(_ progress: LibraryImport.Progress) -> String {
        appState.libraryImport.isStopping
            ? String(localized: "Stopping\u{2026}")
            : String(localized: "\(progress.done.formatted()) of \(progress.total.formatted())")
    }
}
