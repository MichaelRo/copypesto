// SPDX-License-Identifier: MIT
import SwiftUI

/// The Ask control that leads the search page's matches (ADR 0116, design A): the app's Ask chip moved to the
/// keyboard, sparkles and "Ask". It is a card where the matches are cards and a pill where they are pills, plain while
/// the words read like a search, in the accent once they read like a question, and a spinner while it asks.
struct KeyboardAskControl: View {
    enum Form {
        case card(height: CGFloat)
        case pill(height: CGFloat)
    }

    let form: Form
    let isQuestion: Bool
    let isAsking: Bool
    let ask: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.pestoAccent) private var accent

    static let cardWidth: CGFloat = 80

    var body: some View {
        let dark = colorScheme == .dark
        let drawsAccent = isQuestion || isAsking
        let ink = drawsAccent ? accent : Color.primary
        Button {
            if !isAsking { ask() }
        } label: {
            label(ink: ink)
                .frame(width: width, height: height)
                .background { background(dark: dark, drawsAccent: drawsAccent) }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Ask"))
        .accessibilityValue(isAsking ? Text("Asking…") : Text(verbatim: ""))
        .accessibilityHint(Text("Finds clips by what the words describe"))
    }

    private var width: CGFloat? {
        if case .card = form { return Self.cardWidth }
        return nil
    }

    private var height: CGFloat {
        switch form {
        case let .card(height), let .pill(height): height
        }
    }

    private var isCard: Bool {
        if case .card = form { return true }
        return false
    }

    private func label(ink: Color) -> some View {
        HStack(spacing: 5) {
            if isAsking {
                ProgressView().controlSize(.small).tint(ink)
            } else {
                Image(systemName: "sparkles").imageScale(.small)
            }
            (isAsking ? Text("Asking…") : Text("Ask"))
                .fontWeight(isCard ? .semibold : .regular)
                .lineLimit(1)
                .fixedSize()
        }
        .font(.subheadline)
        .foregroundStyle(ink)
        .padding(.horizontal, isCard ? 8 : 12)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func background(dark: Bool, drawsAccent: Bool) -> some View {
        let fill = KeyboardKeyStyle.fill(isAccent: false, isFunction: false, pressed: false, dark: dark, accent: accent)
        let shape = isCard
            ? AnyShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            : AnyShape(Capsule())
        shape.fill(fill)
            .overlay {
                if drawsAccent {
                    shape.fill(accent.opacity(dark ? 0.22 : 0.09))
                    shape.stroke(accent.opacity(dark ? 0.55 : 0.45), lineWidth: 1)
                }
            }
            .shadow(color: KeyboardChrome.keyShadow(dark: dark), radius: 0, x: 0, y: 1)
    }
}
