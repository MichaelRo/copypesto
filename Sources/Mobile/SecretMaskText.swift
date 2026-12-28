// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// C11: Calm Swiss Vault mask layout for all 9 secret categories on iOS/iPadOS (never reads plaintext).
struct SecretMaskText: View {
    let display: SecretMaskDisplay
    @Environment(\.colorSchemeContrast) private var contrast

    init(display: SecretMaskDisplay) {
        self.display = display
    }

    init(mask: String, isCardNumber: Bool) {
        display = SecretMaskFormatter.parse(
            category: isCardNumber ? .creditCard : .markedSecret,
            maskedPreview: mask
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            if display.isPEMBlock {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\u{2500}\u{2500} BEGIN KEY \u{2500}\u{2500}")
                        .font(.caption2.monospaced().weight(.medium))
                        .foregroundStyle(AdaptiveContrast.quiet(contrast))
                        .lineLimit(1)
                    Text(display.maskBody)
                        .font(.callout.monospaced().weight(.medium))
                        .foregroundStyle(AdaptiveContrast.quiet(contrast))
                        .lineLimit(1)
                }
            } else if let compact = display.compactMask, let tail = display.tailAccent {
                ViewThatFits(in: .horizontal) {
                    Text(attributed(lead: nil, body: display.maskBody, tail: tail)).fixedSize()
                    Text(attributed(lead: nil, body: String(compact.dropLast(tail.count)), tail: tail)).fixedSize()
                    Text(attributed(lead: nil, body: String(compact.dropLast(tail.count)), tail: tail))
                        .minimumScaleFactor(0.55)
                }
                .lineLimit(1)
            } else {
                Text(attributed(lead: display.leadAccent, body: display.maskBody, tail: display.tailAccent))
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
            }
            if let subline = display.subline {
                Text(subline)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(AdaptiveContrast.quiet(contrast))
                    .lineLimit(1)
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }

    private func attributed(lead: String?, body: String, tail: String?) -> AttributedString {
        var out = AttributedString()
        if let lead {
            var part = AttributedString(lead)
            part.font = .callout.monospaced().weight(.semibold)
            part.foregroundColor = Color.primary.opacity(0.94)
            out.append(part)
        }
        var mid = AttributedString(body)
        mid.font = .callout.monospaced().weight(.medium)
        mid.foregroundColor = Color.primary.opacity(contrast == .increased ? 0.84 : 0.56)
        out.append(mid)
        if let tail {
            var end = AttributedString(tail)
            end.font = .callout.monospaced().weight(.bold)
            end.foregroundColor = Color.primary.opacity(0.96)
            out.append(end)
        }
        return out
    }

    static func short(_ mask: String) -> String {
        SecretMaskFormatter.shortCardMask(mask)
    }
}
