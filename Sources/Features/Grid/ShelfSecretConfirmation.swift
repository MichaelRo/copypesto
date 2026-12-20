// SPDX-License-Identifier: MIT
import SwiftUI

/// The warning before unmasking a clip that matched a hard secret rule (card number, key, token, or password hash),
/// drawn inside the shelf. A system alert pulls focus away from the non-activating panel and breaks Return/Escape
/// muscle memory; here the shelf's own key handling answers it (`KeyNavCoordinator.isConfirming`), and confirming
/// immediately hands off to a fresh Touch ID / password check (ADR 0003).
struct ShelfSecretConfirmation: View {
    let surface: AppState.SecretConfirmationSurface
    let onConfirm: () -> Void
    let onCancel: () -> Void
    /// Moves VoiceOver onto the warning, as `ShelfDeleteConfirmation` does, so Return is never a surprise.
    @AccessibilityFocusState private var isFocused: Bool

    private var title: String {
        surface == .shelf
            ? String(localized: "Show this clip on the shelf?")
            : String(localized: "Show this clip?")
    }

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "exclamationmark.shield.fill")
                    .font(.headline)
                    .foregroundStyle(Color.statusWarning)
                    .accessibilityHidden(true)
                Text(title)
                    .scaledFont(size: 13, weight: .semibold)
            }
            Text(
                "Pesto detected a card number, key, token, or password hash. "
                    + "Showing it unmasks only this clip after Touch ID or your password (\u{2318}Z undoes). "
                    + "Future copies stay hidden."
            )
            .scaledFont(size: 11)
            .pestoQuiet()
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Button("Cancel", action: onCancel)
                    .buttonStyle(.pestoCapsule(.secondary))
                    .accessibilityIdentifier(AccessibilityID.hardSecretCancelButton)
                Button(role: .destructive, action: onConfirm) {
                    Label("Show Anyway", systemImage: "lock.open")
                }
                .buttonStyle(.pestoCapsule(.confirmDestructive))
                .accessibilityIdentifier(AccessibilityID.hardSecretConfirmButton)
            }
            .padding(.top, 2)
            HStack(spacing: 5) {
                Keycap(symbol: "return", size: .compact, solid: true)
                Text("to show anyway")
                Keycap(symbol: "esc", size: .compact, solid: true).padding(.leading, 6)
                Text("to cancel")
            }
            .scaledFont(size: 11, maxScale: 1.3)
            .foregroundStyle(.primary)
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isStaticText)
            .accessibilityLabel("Return to show anyway, Escape to cancel")
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .frame(width: 380)
        // Solid, not material: over the cards behind it every line of text fails contrast in light mode.
        .background(Color.opaqueSurface)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityIdentifier(AccessibilityID.hardSecretConfirmationCard)
        .accessibilityLabel(title)
        .accessibilityFocused($isFocused)
        .onAppear {
            isFocused = true
            Announcer.announce(String(localized: "\(title) Return shows anyway, Escape cancels."))
        }
    }
}
