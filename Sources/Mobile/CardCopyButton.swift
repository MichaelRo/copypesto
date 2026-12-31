// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// The Copy button at the end of a card's foot line, there only while a tap on the card opens it (`CardTapAction`).
/// VoiceOver reaches it as the card's Copy action, since a card speaks as one element.
struct CardCopyButton: View {
    static let footReserve: CGFloat = 30

    var onPicture = false
    let action: () -> Void
    @Environment(\.pestoSurface) private var surface
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        Button(action: action) {
            Image(systemName: "doc.on.doc")
                .font(.footnote.weight(.medium))
                .foregroundStyle(.primary.opacity(contrast == .increased ? 1 : onPicture ? 0.9 : 0.65))
                .frame(width: 28, height: 28)
                .background {
                    if onPicture {
                        Circle().fill(surface.opacity(PictureScrim.pillOpacity)).overlay {
                            Circle().strokeBorder(
                                Color.primary.opacity(contrast == .increased ? 0.32 : 0.14),
                                lineWidth: contrast == .increased ? 1 : 0.5
                            )
                        }
                    }
                }
                .frame(width: TouchTarget.minimum, height: TouchTarget.minimum, alignment: .bottomTrailing)
                .padding(.trailing, 5)
                .padding(.bottom, 4)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }
}

extension CardFace {
    /// Whether the face draws a picture or a color under the foot line, where the Copy button needs its own ground.
    var reachesFoot: Bool {
        switch self {
        case .picture, .linkPicture, .color, .shownSecretPicture: true
        default: false
        }
    }
}
