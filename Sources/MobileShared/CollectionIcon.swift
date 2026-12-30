// SPDX-License-Identifier: MIT
#if canImport(PestoExtensionCore)
import PestoExtensionCore
#else
import PestoCore
#endif
import SwiftUI

/// A collection's icon as the Mac stores it: an SF Symbol name or an emoji (`CollectionSymbol.isEmoji`).
public struct CollectionIcon: View {
    public let symbol: String

    public init(symbol: String) {
        self.symbol = symbol
    }

    public var body: some View {
        if CollectionSymbol.isEmoji(symbol) {
            Text(symbol)
        } else {
            Image(systemName: symbol)
        }
    }
}
