// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI
import UIKit

/// What every step has in common: the art (hidden at accessibility sizes), the title that says which step this is to
/// VoiceOver, the line under it, then the step's own content, all in a scroll view above the pinned buttons.
struct WelcomePage<Art: View, Content: View>: View {
    let stepNumber: Int
    let isActive: Bool
    let title: String
    let line: String
    @ViewBuilder var art: Art
    @ViewBuilder var content: Content
    @Environment(\.dynamicTypeSize) private var typeSize
    @AccessibilityFocusState private var titleIsFocused: Bool
    @State private var contentHeight: CGFloat = 0

    var body: some View {
        GeometryReader { proxy in
            let overflows = isOverflowing(proxy.size.height)
            ScrollView {
                VStack(spacing: 18) {
                    if !typeSize.isAccessibilitySize {
                        art.frame(maxWidth: artWidth(in: proxy.size.height)).padding(.bottom, 4)
                    }
                    VStack(spacing: 10) {
                        Text(title)
                            .font(.title.bold())
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityLabel(Text("Step \(stepNumber) of \(WelcomeModel.stepCount). \(title)"))
                            .accessibilityAddTraits(.isHeader)
                            .accessibilityFocused($titleIsFocused)
                        Text(line)
                            .font(.body)
                            .pestoQuiet()
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    content
                }
                .padding(.horizontal, 24)
                .padding(.top, 8)
                .padding(.bottom, overflows ? 40 : 16)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity, minHeight: proxy.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
            .onScrollGeometryChange(for: CGFloat.self, of: \.contentSize.height) { _, height in
                // The room the fade needs is not counted, or a page that just fits would switch it on and off.
                contentHeight = height - (overflows ? 24 : 0)
            }
            .mask(alignment: .top) { scrollFade(overflows) }
            .onChange(of: isActive) { _, active in
                guard active else { return }
                Task { titleIsFocused = true }
            }
        }
    }

    /// The art gives way first on a short screen: at most a third of the page's height, so the words stay on it.
    private func artWidth(in height: CGFloat) -> CGFloat {
        let widest: CGFloat = UIDevice.current.userInterfaceIdiom == .pad ? 220 : 340
        return min(widest, max(160, height * 0.42))
    }

    private func isOverflowing(_ height: CGFloat) -> Bool {
        typeSize.isAccessibilitySize || contentHeight > height + 1
    }

    /// Text that runs under the buttons fades out at its lower edge instead of being cut.
    @ViewBuilder
    private func scrollFade(_ overflows: Bool) -> some View {
        if overflows {
            VStack(spacing: 0) {
                Rectangle()
                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 28)
            }
        } else {
            Rectangle()
        }
    }
}

struct WelcomeRow: View {
    let symbol: String
    let title: LocalizedStringResource
    let text: LocalizedStringResource
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.pestoAccent) private var accent

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 14))
        layout {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(accent)
                .frame(width: 32, alignment: typeSize.isAccessibilitySize ? .leading : .center)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.headline)
                    .fixedSize(horizontal: false, vertical: true)
                Text(text)
                    .font(.subheadline)
                    .pestoQuiet()
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
