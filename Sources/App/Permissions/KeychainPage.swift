// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// The step before macOS asks for the login password (ADR 0002): why it will ask, what to press there, and what a no
/// means. It never draws the system's dialog and never asks for a password itself.
struct KeychainPage: View {
    let stage: KeyApproval.Stage
    let goOn: () -> Void
    let quit: () -> Void

    @Environment(\.pestoSurface) private var surface

    static let width: CGFloat = 520

    var body: some View {
        content
            .frame(maxHeight: .infinity, alignment: .top)
            .background(surface.ignoresSafeArea())
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(AccessibilityID.keychainPage)
    }

    private var content: some View {
        VStack(spacing: 26) {
            WelcomeBrand()
            if hasTheDialogAbove { Spacer(minLength: 0) }
            KeychainCard(stage: stage, goOn: goOn, quit: quit)
        }
        .padding(.horizontal, 36)
        .padding(.top, 44)
        .padding(.bottom, 32)
        .frame(width: Self.width)
    }

    /// macOS puts its dialog over the upper part of the page, so what to press there stands below it.
    private var hasTheDialogAbove: Bool {
        [.asking, .unlocking].contains(stage)
    }

    static func origin(centered frame: CGRect, on screen: CGRect) -> CGPoint {
        CGPoint(x: frame.minX, y: max(frame.minY - 60, min(frame.minY, screen.minY + 12)))
    }

    /// One size for every stage, so the window keeps its place under the system's dialog.
    static var size: CGSize {
        let heights = KeyApproval.Stage.allCases.map { stage in
            let page = KeychainPage(stage: stage, goOn: {}, quit: {}).content.fixedSize(
                horizontal: false,
                vertical: true
            )
            return NSHostingController(rootView: page)
                .sizeThatFits(in: CGSize(width: width, height: 2000)).height
        }
        return CGSize(width: width, height: (heights.max() ?? 0).rounded(.up))
    }
}
