// SPDX-License-Identifier: MIT
import SwiftUI

struct WordmarkView: View {
    let scaledHeight: CGFloat
    let accent: Color

    var body: some View {
        let size = WordmarkMetrics.size(scaledHeight: scaledHeight)
        Image("PestoWordmark")
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .frame(width: size.width, height: size.height)
            .fixedSize()
            .foregroundStyle(accent)
            .accessibilityLabel(Text("Pesto"))
    }
}
