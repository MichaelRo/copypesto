// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// Pesto in three seconds: the shortcut lights up, the shelf rises, a clip is picked and its text lands. It plays once
/// and then the clips are there to try, with the shelf's own gestures: a click selects, a double-click pastes. Under
/// Reduce Motion it starts at the end.
struct OnboardingDemo: View {
    private static let kinds: [SampleCardStrip.Kind] = [.text, .link, .color, .code]
    private static let script: [(DemoShelf.Frame, Duration)] = [
        (.keys, .milliseconds(500)), (.shelf, .milliseconds(800)), (.picking, .milliseconds(550)),
        (.landed, .milliseconds(650))
    ]

    /// What of the document stays above the shelf: down to the line the clip lands on.
    private static let documentLines: CGFloat = 98
    private static let ink = Color(brand: "1E3A28")

    let height: CGFloat
    private let shortcut = ShelfShortcut()
    private let startsStill: Bool
    private let focus: FocusState<OnboardingWelcomePage.Focus?>.Binding
    @AppStorage(Setting.cardSize) private var cardSizeRaw: String
    @AppStorage(Setting.cardWidth) private var cardWidth: Int
    @State private var demo: DemoShelf
    @Environment(\.colorScheme) private var scheme
    @Environment(\.pestoSurface) private var surface
    @Environment(\.pestoAccent) private var accent

    init(
        height: CGFloat, focus: FocusState<OnboardingWelcomePage.Focus?>.Binding, frame: DemoShelf.Frame? = nil
    ) {
        self.focus = focus
        self.height = height
        _demo = State(initialValue: DemoShelf(
            clips: Self.kinds.count, frame: frame ?? (Self.moves ? .writing : .landed)
        ))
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
            shelf.offset(y: demo.isShelfUp ? 0 : height)
            if demo.frame == .keys, !shortcut.label.isEmpty { keys.transition(.opacity) }
            if demo.frame == .picking { pointer.transition(.opacity).allowsHitTesting(false) }
        }
        .frame(height: height)
        .clipShape(.rect(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.primary.opacity(0.13)))
        .overlay {
            if focus.wrappedValue == .demo, NSApp.isFullKeyboardAccessEnabled {
                RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(accent, lineWidth: 3)
            }
        }
        .environment(\.dynamicTypeSize, .large)
        .focusable()
        .focusEffectDisabled()
        .focused(focus, equals: .demo)
        .onMoveCommand(perform: move)
        .onKeyPress(.space) {
            paste(demo.selected)
            return .handled
        }
        .task { await play() }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Demo of the Pesto shelf")
        .accessibilityIdentifier(AccessibilityID.onboardingDemo)
    }

    private func play() async {
        guard Self.moves, !startsStill else { return }
        for (next, pause) in Self.script {
            try? await Task.sleep(for: pause)
            guard !Task.isCancelled, !demo.isTheirs else { return }
            withAnimation(Motion.animation(next == .shelf ? .pestoWash : .pestoMove)) { demo.play(next) }
        }
    }

    private func select(_ clip: Int) {
        demo.select(clip)
        focus.wrappedValue = .demo
    }

    private func paste(_ clip: Int) {
        guard demo.isShelfUp else { return }
        withAnimation(Motion.animation(.pestoPop)) { demo.paste(clip) }
        Announcer.announce(String(localized: "Pasted into the demo: \(Self.kinds[clip].sample)"))
    }

    private func move(_ direction: MoveCommandDirection) {
        switch direction {
        case .left: demo.move(by: -1)
        case .right: demo.move(by: 1)
        default: break
        }
    }

    // MARK: - What it draws

    private var document: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 5) {
                ForEach(0..<3, id: \.self) { _ in Circle().fill(.black.opacity(0.15)).frame(width: 7, height: 7) }
                Spacer()
                if demo.invites {
                    Text("Your turn: double-click a clip")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Self.ink)
                        .transition(.opacity)
                }
            }
            .frame(height: 12)
            Capsule().fill(.black.opacity(0.14)).frame(width: 210, height: 6)
            HStack(spacing: 3) {
                if demo.frame == .landed {
                    landedClip.id(demo.pastes).transition(.opacity)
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
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isImage)
        .accessibilityLabel("Demo document")
        .accessibilityValue(demo.frame == .landed ? Self.kinds[demo.landed].sample : "")
    }

    private var landedClip: some View {
        let kind = Self.kinds[demo.landed]
        return HStack(spacing: 6) {
            if kind == .color {
                RoundedRectangle(cornerRadius: 3).fill(Color(hex: kind.sample) ?? .clear).frame(width: 14, height: 14)
            }
            Text(kind.sample)
                .font(kind == .code ? .callout.monospaced() : .body.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .truncationMode(.middle)
        }
        .foregroundStyle(Self.ink)
        .padding(.horizontal, 5)
        .padding(.vertical, 2)
        .background(Color(brand: "6DBE85").opacity(0.35), in: .rect(cornerRadius: 5))
    }

    /// The shelf's own cards, so the picture is the thing itself. The row runs off the right edge as the shelf's does.
    /// The demo is one stop for the Tab key, with the arrows inside and Space to paste; Return stays the main button's.
    private var shelf: some View {
        SampleCardStrip(
            kinds: Self.kinds, scale: cardScale,
            tryOut: .init(selected: demo.selected, select: select, paste: paste)
        )
        .padding(12)
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        .background(surface)
        .overlay(alignment: .top) { Rectangle().fill(.primary.opacity(0.13)).frame(height: 1) }
        .shelfSurfaceEnvironment()
    }

    private var cardScale: CGFloat {
        let card = CardSize.dimensions(sizeRaw: cardSizeRaw, customWidth: cardWidth)
        return min((height - Self.documentLines - 24) / card.height, 128 / card.width)
    }

    private var keys: some View {
        ShortcutKeycaps(label: shortcut.label, spoken: shortcut.spoken)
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
