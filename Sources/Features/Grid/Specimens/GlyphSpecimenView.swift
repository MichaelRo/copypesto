// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// C1: Specimen Stage & Typographic Loupe for single emoji, 2–3 emoji clusters, and single symbols with subtle
/// cap/baseline guides and a 10pt Unicode name caption.
struct GlyphSpecimenView: View {
    @Environment(\.colorSchemeContrast) private var contrast
    let specimen: GlyphSpecimen
    let scaleWidth: CGFloat

    private func scaled(_ base: CGFloat) -> CGFloat {
        CardTextScale.size(base, cardWidth: scaleWidth)
    }

    var body: some View {
        switch specimen {
        case let .emoji(text, count):
            let points: CGFloat = switch count {
            case 1: 64
            case 2: 44
            default: 34
            }
            Text(text)
                .scaledFont(size: scaled(points), maxScale: 1.25)
                .minimumScaleFactor(0.55)
                .lineLimit(1)
                .offset(y: count == 1 ? -3 : 0)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case let .symbol(glyph, unicodeName):
            VStack(spacing: scaleWidth < 170 ? 2 : 4) {
                ZStack {
                    VStack(spacing: 0) {
                        Rectangle()
                            .fill(Color.primary.opacity(contrast == .increased ? 0.22 : 0.08))
                            .frame(height: 0.5)
                        Spacer(minLength: 0)
                        Rectangle()
                            .fill(Color.primary.opacity(contrast == .increased ? 0.22 : 0.08))
                            .frame(height: 0.5)
                    }
                    .frame(width: scaled(72), height: scaled(42))
                    Text(glyph)
                        .scaledFont(size: scaled(48), weight: .light, design: .rounded, maxScale: 1.2)
                        .foregroundStyle(.primary.opacity(0.92))
                        .minimumScaleFactor(0.6)
                        .lineLimit(1)
                }
                if let unicodeName {
                    Text(unicodeName)
                        .scaledFont(size: 10, weight: .medium, maxScale: 1.15)
                        .foregroundStyle(AdaptiveContrast.quiet(contrast))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
