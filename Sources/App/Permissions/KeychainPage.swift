// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// The step before macOS asks for the login password (ADR 0002): why it will ask, what to press there, and what a no
/// means. It never draws the system's dialog and never asks for a password itself.
struct KeychainPage: View {
    let stage: KeyApproval.Stage
    /// macOS asks for each key by itself.
    var questions = 1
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
            KeychainCard(stage: stage, questions: questions, goOn: goOn, quit: quit)
        }
        .padding(.horizontal, 36)
        .padding(.top, 44)
        .padding(.bottom, 32)
        .frame(width: Self.width)
    }

    /// One size for every stage, so the window keeps its place under the system's dialog.
    static var size: CGSize {
        let heights = KeyApproval.Stage.allCases.flatMap { stage in
            [1, 2].map { questions in
                NSHostingController(
                    rootView: KeychainPage(stage: stage, questions: questions, goOn: {}, quit: {}).content
                ).sizeThatFits(in: CGSize(width: width, height: 2000)).height
            }
        }
        return CGSize(width: width, height: (heights.max() ?? 0).rounded(.up))
    }
}
