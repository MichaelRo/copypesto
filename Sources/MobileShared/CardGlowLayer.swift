// SPDX-License-Identifier: MIT
#if canImport(PestoExtensionCore)
import PestoExtensionCore
#else
import PestoCore
#endif
import SwiftUI

/// The foot glow drawn behind a card's content and over its fill (ADR 0013): Core's `CardGlow` rising from the foot.
/// `reach` stretches the stops for a short card (the keyboard's), where 40% of the height is too little to read.
public struct CardGlowLayer: View {
    public let glow: CardGlow?
    public var reach = 1.0

    public init(glow: CardGlow?, reach: Double = 1.0) {
        self.glow = glow
        self.reach = reach
    }

    public var body: some View {
        if let glow, let color = Color(hex: glow.hex) {
            LinearGradient(
                stops: CardGlow.stops.map { stop in
                    .init(color: color.opacity(glow.opacity * stop.share), location: min(stop.location * reach, 1))
                },
                startPoint: .bottom, endPoint: .top
            )
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    /// Faces that carry their own color or a picture keep it: the glow is for faces drawn on the card's fill.
    public static func shows(on face: CardFace) -> Bool {
        switch face {
        case .text, .glyph, .shortText, .entity, .table, .structuredText, .code, .link, .file, .shownSecret,
             .covered(isSecret: true):
            true
        case .picture, .shownSecretPicture, .linkPicture, .color, .covered(isSecret: false):
            false
        }
    }
}
