// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI
import UIKit

/// What both welcome steps share: optional header/art (art hides at accessibility sizes), a VoiceOver-focused title
/// naming the step, a quiet subtitle, and the step's content inside a scroll view with a soft lower fade above the
/// pinned primary button.
struct WelcomePage<Art: View, Content: View>: View {
    private static var bottomPadding: CGFloat {
        10
    }

    private static var overflowExtraBottom: CGFloat {
        30
    }

    let stepNumber: Int
    let isActive: Bool
    let title: String
    let line: String
    var showsBrand = false
    @ViewBuilder var art: Art
    @ViewBuilder var content: Content
    @Environment(\.dynamicTypeSize) private var typeSize
    @AccessibilityFocusState private var titleIsFocused: Bool
    @State private var contentHeight: CGFloat = 0

    private var isPad: Bool {
        UIDevice.current.userInterfaceIdiom == .pad
    }

    var body: some View {
        GeometryReader { proxy in
            let overflows = isOverflowing(proxy.size.height)
            ScrollView {
                VStack(spacing: isPad ? 12 : 16) {
                    if showsBrand {
                        MobileWelcomeBrand()
                            .padding(.top, isPad ? 0 : 2)
                    }
                    if !typeSize.isAccessibilitySize {
                        art.frame(maxWidth: artWidth(in: proxy.size.height))
                    }
                    VStack(spacing: isPad ? 4 : 8) {
                        Text(title)
                            .font(.title.bold())
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityLabel(Text("Step \(stepNumber) of \(WelcomeModel.stepCount). \(title)"))
                            .accessibilityAddTraits(.isHeader)
                            .accessibilityFocused($titleIsFocused)
                        Text(line)
                            .font(.subheadline)
                            .pestoQuiet()
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    content
                }
                .padding(.horizontal, 20)
                .padding(.top, isPad ? 0 : 6)
                .padding(.bottom, Self.bottomPadding + (overflows ? Self.overflowExtraBottom : 0))
                .frame(maxWidth: 500)
                .frame(maxWidth: .infinity, minHeight: proxy.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
            .onScrollGeometryChange(for: CGFloat.self, of: \.contentSize.height) { _, height in
                // Subtract the exact overflow padding so a page that just fits never latches the fade on.
                contentHeight = height - (overflows ? Self.overflowExtraBottom : 0)
            }
            .mask(alignment: .top) { scrollFade(overflows) }
            .task(id: isActive) {
                guard isActive else { return }
                try? await Task.sleep(for: .milliseconds(Motion.reduceMotion ? 50 : 280))
                guard !Task.isCancelled, isActive else { return }
                titleIsFocused = true
            }
        }
    }

    /// Keeps the jar art compact so Page 1 fits comfortably above the fold on 6.1-inch iPhones and iPad form sheets.
    private func artWidth(in height: CGFloat) -> CGFloat {
        let widest: CGFloat = isPad ? 185 : 215
        return min(widest, max(145, height * 0.34))
    }

    private func isOverflowing(_ height: CGFloat) -> Bool {
        typeSize.isAccessibilitySize || contentHeight > height + 1
    }

    /// Text that runs under the footer button fades out cleanly instead of cutting off.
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
            : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
        layout {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(accent)
                .frame(width: 28, alignment: typeSize.isAccessibilitySize ? .leading : .center)
                .padding(.top, typeSize.isAccessibilitySize ? 0 : 1)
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
