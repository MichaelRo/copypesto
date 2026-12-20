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
    @Environment(\.colorSchemeContrast) private var contrast

    private var title: String {
        surface == .shelf
            ? String(localized: "Show this clip on the shelf?")
            : String(localized: "Show this clip?")
    }

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "exclamationmark.shield.fill")
                .font(.title2.weight(.medium))
                .foregroundStyle(Color.statusWarning)
                .accessibilityHidden(true)
            Text(title)
                .scaledFont(size: 13, weight: .semibold)
            Text(
                "Pesto detected a card number, key, token, or password hash. "
                    + "Showing it unmasks only this clip on this Mac. Future copies stay hidden."
            )
            .scaledFont(size: 11)
            .pestoQuiet()
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            Text("Touch ID or your password comes next. You can undo with \u{2318}Z.")
                .scaledFont(size: 11)
                .foregroundStyle(AdaptiveContrast.quiet(contrast))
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
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .frame(width: 360)
        // Solid, not material: over the cards behind it every line of text fails contrast in light mode.
        .background(Color.opaqueSurface)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityLabel(title)
        .accessibilityFocused($isFocused)
        .onAppear {
            isFocused = true
            Announcer.announce(String(localized: "\(title) Return shows anyway, Escape cancels."))
        }
    }
}
