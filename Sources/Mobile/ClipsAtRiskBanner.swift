// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// The one-time reminder that many clips have neither sync nor a recent backup (ADR 0012): each button opens the page
/// that fixes it, ✕ closes the reminder for good.
struct ClipsAtRiskBanner: View {
    let count: Int
    @Environment(MobileAppState.self) private var appState
    @Environment(LibraryModel.self) private var library

    private var message: String {
        MobileSetupText.isPad
            ? String(
                localized: """
                If you lose this iPad or delete Pesto, you could lose your \(count) clips. \
                Turn on Sync or save a backup.
                """
            )
            : String(
                localized: """
                If you lose this iPhone or delete Pesto, you could lose your \(count) clips. \
                Turn on Sync or save a backup.
                """
            )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 8) {
                Text(message)
                    .font(.subheadline)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilitySortPriority(4)
                Button("Not Now", systemImage: "xmark") { appState.dismissClipsAtRisk() }
                    .labelStyle(.iconOnly)
                    .pestoQuiet()
                    .frame(minWidth: TouchTarget.minimum, minHeight: TouchTarget.minimum)
                    .contentShape(.rect)
                    .padding(.top, -10)
                    .padding(.trailing, -10)
                    .accessibilitySortPriority(1)
                    .accessibilityIdentifier(MobileAccessibilityID.clipsAtRiskDismiss)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { actionButtons }
                VStack(alignment: .leading, spacing: 8) { actionButtons }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .mobileGlassChrome(in: .rect(cornerRadius: 22), interactive: true)
        .frame(maxWidth: 560)
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
        .transition(.move(edge: .bottom).combined(with: .opacity))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(MobileAccessibilityID.clipsAtRisk)
        .onAppear { appState.clipsAtRiskWasShown() }
    }

    @ViewBuilder
    private var actionButtons: some View {
        Button { open(.sync) } label: {
            Text("Set Up Sync\u{2026}")
                .frame(minHeight: TouchTarget.minimum - 10)
        }
        .buttonStyle(.pestoProminent)
        .frame(minHeight: TouchTarget.minimum)
        .contentShape(.rect)
        .accessibilitySortPriority(3)
        .accessibilityIdentifier(MobileAccessibilityID.clipsAtRiskSync)

        Button { open(.backup) } label: {
            Text("Back Up\u{2026}")
                .frame(minHeight: TouchTarget.minimum - 10)
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.roundedRectangle(radius: 7))
        .frame(minHeight: TouchTarget.minimum)
        .contentShape(.rect)
        .accessibilitySortPriority(2)
        .accessibilityIdentifier(MobileAccessibilityID.clipsAtRiskBackup)
    }

    private func open(_ page: LibraryModel.SettingsDestination) {
        appState.dismissClipsAtRisk()
        library.openSettings(at: page)
    }
}
