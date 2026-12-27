// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// "Add what you copied", offered when the clipboard changed while Pesto was away. Its action is the system Paste
/// button, so adding it never asks for permission; the clipboard is not read to show it.
struct ClipboardOfferBanner: View {
    @Environment(MobileAppState.self) private var appState
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        BannerRow {
            Text("Add what you copied")
                .fixedSize(horizontal: false, vertical: true)
            if !typeSize.isAccessibilitySize { Spacer(minLength: 8) }
            HStack(spacing: 10) {
                PasteButton(supportedContentTypes: ItemProviderCapture.acceptedTypes) { providers in
                    Task { await appState.takeClipboardOffer(providers) }
                }
                .labelStyle(.titleAndIcon)
                .buttonBorderShape(.capsule)
                .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                Button("Not Now", systemImage: "xmark") { appState.dismissClipboardOffer() }
                    .labelStyle(.iconOnly)
                    .pestoQuiet()
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, 10)
        .padding(.vertical, 8)
        .bannerChrome()
        .frame(maxWidth: 560)
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
        .transition(.move(edge: .bottom).combined(with: .opacity))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(MobileAccessibilityID.clipboardOffer)
    }
}
