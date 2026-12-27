// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// A secret's mask. A card number keeps its last four digits in a column too narrow for the whole mask: they are what
/// tells one card from another.
struct SecretMaskText: View {
    let mask: String
    let isCardNumber: Bool

    var body: some View {
        Group {
            if isCardNumber {
                ViewThatFits(in: .horizontal) {
                    Text(mask).fixedSize()
                    Text(Self.short(mask)).fixedSize()
                    Text(Self.short(mask)).minimumScaleFactor(0.5)
                }
                .lineLimit(1)
            } else {
                Text(mask).lineLimit(3)
            }
        }
        .font(.callout.monospaced())
        .environment(\.layoutDirection, .leftToRight)
    }

    static func short(_ mask: String) -> String {
        "•••• " + mask.filter(\.isNumber).suffix(4)
    }
}
