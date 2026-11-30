// SPDX-License-Identifier: MIT
import Foundation
import SwiftUI

struct FeedbackLinks: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        feedback(
            "Report a Bug",
            symbol: "ladybug",
            address: "https://github.com/MichaelRo/copypesto/issues/new?template=bug_report.yml"
        )
        feedback(
            "Request a Feature",
            symbol: "lightbulb",
            address: "https://github.com/MichaelRo/copypesto/issues/new?template=feature_request.yml"
        )
        feedback("Contact Support", symbol: "envelope", address: "mailto:hello@copypesto.net")
        feedback(
            "Report a Security Issue Privately", symbol: "lock.shield",
            address: "https://github.com/MichaelRo/copypesto/security/advisories/new"
        )
    }

    private func feedback(_ title: LocalizedStringKey, symbol: String, address: String) -> some View {
        Button {
            if let url = URL(string: address) { openURL(url) }
        } label: {
            Label(title, systemImage: symbol)
        }
    }
}
