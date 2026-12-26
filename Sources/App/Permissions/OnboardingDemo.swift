// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// Pesto in three seconds: the shortcut lights up, the shelf rises, a clip is picked and its text lands. It plays once
/// and rests on the last frame, so nothing moves beside the question below it; a click plays it again. Under Reduce
/// Motion only the last frame is drawn.
struct OnboardingDemo: View {
    enum Frame: Int, Comparable {
        case writing, keys, shelf, picking, landed

        static func < (lhs: Frame, rhs: Frame) -> Bool {
            lhs.rawValue < rhs.rawValue
        }
    }

    static let sample = String(localized: "Toast the pine nuts 3 min, not 4.")
    private static let script: [(Frame, Duration)] = [
        (.keys, .milliseconds(500)), (.shelf, .milliseconds(800)), (.picking, .milliseconds(550)),
        (.landed, .milliseconds(650))
    ]

    let height: CGFloat
    private let startsStill: Bool
    @State private var frame: Frame
    @State private var plays = 0
    @Environment(\.colorScheme) private var scheme
    @Environment(\.pestoAccent) private var accent
    @Environment(\.pestoSurface) private var surface

    init(height: CGFloat, frame: Frame? = nil) {
        self.height = height
        _frame = State(initialValue: frame ?? (Self.moves ? .writing : .landed))
        startsStill = frame != nil
    }

    private static var moves: Bool {
        !Motion.reduceMotion && LaunchMode.current.usesSystemIntegrations
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            LinearGradient(
                colors: scheme == .dark ? [Color(brand: "3D5545"), Color(brand: "2A3A31")]
                    : [Color(brand: "C4DAC7"), Color(brand: "E4E9D6")],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
            document
            if frame >= .shelf { shelf.transition(.move(edge: .bottom)) }
            if frame == .keys { keys.transition(.opacity) }
            if frame == .picking { pointer.transition(.opacity) }
        }
        .frame(height: height)
        .clipShape(.rect(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.primary.opacity(0.13)))
        .environment(\.dynamicTypeSize, .large)
        .contentShape(.rect)
        .onTapGesture { if Self.moves, frame == .landed { plays += 1 } }
        .help(Self.moves ? "Click to play again" : "")
        .task(id: plays) { await play() }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isImage)
        .accessibilityLabel(
            """
            Demo. The Pesto shelf opens below a document, a clip is picked, and its text lands where the \
            person was typing.
            """
        )
    }

    private func play() async {
        guard Self.moves, !startsStill else { return }
        frame = .writing
        for (next, pause) in Self.script {
            try? await Task.sleep(for: pause)
            guard !Task.isCancelled else { return }
            withAnimation(Motion.animation(next == .shelf ? .pestoWash : .pestoMove)) { frame = next }
        }
    }

    // MARK: - What it draws

    private var document: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 5) {
                ForEach(0..<3, id: \.self) { _ in Circle().fill(.black.opacity(0.15)).frame(width: 7, height: 7) }
            }
            Capsule().fill(.black.opacity(0.14)).frame(width: 210, height: 6)
            HStack(spacing: 3) {
                if frame == .landed {
                    Text(Self.sample)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Color(brand: "1E3A28"))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(Color(brand: "6DBE85").opacity(0.35), in: .rect(cornerRadius: 5))
                }
                RoundedRectangle(cornerRadius: 1).fill(Color(brand: "2F7A49")).frame(width: 2, height: 16)
            }
            Spacer(minLength: 0)
        }
        .padding(13)
        .frame(width: 312, alignment: .topLeading)
        .background(Color(brand: "FBF9F1"), in: .rect(cornerRadius: 12, style: .continuous))
        .compositingGroup()
        .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
        .padding(.top, height * 0.09)
    }

    private var shelf: some View {
        HStack(spacing: 10) {
            clip(isFocused: true) { Text(Self.sample).fontWeight(.semibold) }
            clip {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: "example.com").fontWeight(.semibold)
                    Text(verbatim: "/recipes/pesto").font(.subheadline).opacity(0.75)
                }
            }
            clip(fill: Color(brand: "C0694F")) {
                Text(verbatim: "#C0694F").fontWeight(.bold).foregroundStyle(.black)
            }
        }
        .font(.callout)
        .padding(12)
        .background(surface)
        .overlay(alignment: .top) { Rectangle().fill(.primary.opacity(0.13)).frame(height: 1) }
    }

    private func clip(isFocused: Bool = false, fill: Color? = nil, @ViewBuilder _ content: () -> some View)
        -> some View
    {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return content()
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(11)
            .frame(height: height * 0.38)
            .background { if let fill { shape.fill(fill) } }
            .welcomeCard(radius: 12, isOn: fill == nil)
            .overlay { if isFocused { shape.strokeBorder(accent, lineWidth: 2.5) } }
    }

    private var keys: some View {
        ShortcutKeycaps(label: OnboardingView.shortcutLabel)
            .scaleEffect(1.4)
            .padding(.horizontal, 34)
            .padding(.vertical, 16)
            .background(surface, in: .rect(cornerRadius: 14, style: .continuous))
            .shadow(color: .black.opacity(0.25), radius: 8, y: 3)
            .padding(.bottom, height * 0.17)
    }

    private var pointer: some View {
        Image(systemName: "cursorarrow")
            .font(.title.weight(.medium))
            .foregroundStyle(.black)
            .shadow(color: .white, radius: 1)
            .shadow(color: .black.opacity(0.4), radius: 3)
            .offset(x: -108, y: -height * 0.11)
    }
}

private extension Color {
    init(brand hex: String) {
        self = Color(hex: hex) ?? .clear
    }
}
