// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// The jar and the word at the top of the welcome and of the Keychain page.
struct WelcomeBrand: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.pestoAccent) private var accent

    var body: some View {
        HStack(spacing: 11) {
            Image("AppIconBasil").resizable().frame(width: 40, height: 40)
            Image("PestoWordmark")
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
                .frame(height: 27)
                .foregroundStyle(Color(hex: scheme == .dark ? BrandPalette.parmesan : BrandPalette.accentLight) ??
                    accent)
                .offset(y: 3)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Pesto")
        .accessibilityAddTraits(.isImage)
    }
}
