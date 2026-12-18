// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// The one-time banner for a person who adds copies with the Paste button (ADR 0012): Turn On switches on "Add copies
/// when Pesto opens", ✕ closes it for good.
struct AddCopiesTipBanner: View {
    let count: Int
    @Environment(MobileAppState.self) private var appState

    private var message: String {
        // swiftlint:disable line_length
        String(
            localized: "You added \(count) copies with Paste. Add copies as soon as you open Pesto? iOS asks before each paste."
        )
        // swiftlint:enable line_length
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 8) {
                Text(message)
                    .font(.subheadline)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilitySortPriority(3)
                Button("Not Now", systemImage: "xmark") { appState.dismissAddCopiesTip() }
                    .labelStyle(.iconOnly)
                    .foregroundStyle(.secondary)
                    .frame(minWidth: TouchTarget.minimum, minHeight: TouchTarget.minimum)
                    .contentShape(.rect)
                    .padding(.top, -10)
                    .padding(.trailing, -10)
                    .accessibilitySortPriority(1)
                    .accessibilityIdentifier(MobileAccessibilityID.addCopiesTipDismiss)
            }
            Button {
                appState.turnOnAddCopiesFromTip()
            } label: {
                Text("Turn On")
                    .frame(minHeight: TouchTarget.minimum - 10)
            }
            .buttonStyle(.pestoProminent)
            .frame(minHeight: TouchTarget.minimum)
            .contentShape(.rect)
            .accessibilitySortPriority(2)
            .accessibilityIdentifier(MobileAccessibilityID.addCopiesTipTurnOn)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .mobileGlassChrome(in: .rect(cornerRadius: 22), interactive: true)
        .frame(maxWidth: 560)
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
        .transition(.move(edge: .bottom).combined(with: .opacity))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(MobileAccessibilityID.addCopiesTip)
    }
}
