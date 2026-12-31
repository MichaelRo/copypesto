// SPDX-License-Identifier: MIT
#if os(macOS)
import SwiftUI

/// Renders switches with Pesto's accent color on macOS 15, where AppKit's native `.switch` style ignores `.tint()`
/// and draws in system blue. macOS 26+ uses the native `.switch` style directly.
struct PestoSwitchToggleStyle: ToggleStyle {
    var compact = false
    @Environment(\.pestoAccent) private var accent
    @Environment(\.controlSize) private var controlSize
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast

    private var trackSize: CGSize {
        switch controlSize {
        case .mini: CGSize(width: 24, height: 14)
        case .small: CGSize(width: 30, height: 17)
        default: CGSize(width: 36, height: 20)
        }
    }

    func makeBody(configuration: Configuration) -> some View {
        let size = trackSize
        let knobSize = size.height - 4
        let travel = (size.width - knobSize - 4) / 2
        let offTrack = colorScheme == .dark ? Color.white.opacity(0.18) : Color.black.opacity(0.14)

        HStack(spacing: compact ? 0 : 12) {
            if !compact {
                configuration.label
                Spacer(minLength: 8)
            }
            Button {
                configuration.isOn.toggle()
            } label: {
                ZStack {
                    Capsule()
                        .fill(configuration.isOn ? accent : offTrack)
                        .overlay {
                            if contrast == .increased {
                                Capsule().strokeBorder(.primary.opacity(0.45), lineWidth: 1)
                            }
                        }
                    Circle()
                        .fill(Color.white)
                        .shadow(color: .black.opacity(0.28), radius: 1, y: 0.5)
                        .frame(width: knobSize, height: knobSize)
                        .offset(x: configuration.isOn ? travel : -travel)
                }
                .frame(width: size.width, height: size.height)
                .opacity(isEnabled ? 1 : 0.45)
                .animation(Motion.animation(.pestoQuick), value: configuration.isOn)
            }
            .buttonStyle(.plain)
            .disabled(!isEnabled)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            guard isEnabled else { return }
            configuration.isOn.toggle()
        }
        .accessibilityElement(children: .combine)
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) {
                configuration.label
            }
        }
    }
}

/// Renders checkboxes with Pesto's accent color on macOS 15, where AppKit's native `.checkbox` ignores `.tint()` and
/// draws system blue (N7). macOS 26+ uses native `.checkbox` directly.
struct PestoCheckboxToggleStyle: ToggleStyle {
    var hidesLabel = false
    @Environment(\.pestoAccent) private var accent
    @Environment(\.pestoAccentLabel) private var accentLabel
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast

    func makeBody(configuration: Configuration) -> some View {
        let uncheckedFill = colorScheme == .dark ? Color.white.opacity(0.10) : Color.black.opacity(0.05)
        let borderOpacity = contrast == .increased ? 0.55 : 0.25

        HStack(spacing: hidesLabel ? 0 : 7) {
            Button {
                configuration.isOn.toggle()
            } label: {
                ZStack {
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(configuration.isOn ? accent : uncheckedFill)
                        .overlay {
                            if !configuration.isOn || contrast == .increased {
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .strokeBorder(Color.primary.opacity(borderOpacity), lineWidth: 1)
                            }
                        }
                    if configuration.isOn {
                        Image(systemName: "checkmark")
                            .font(.caption2.weight(.bold))
                            .scaleEffect(0.88)
                            .foregroundStyle(accentLabel)
                    }
                }
                .frame(width: 14, height: 14)
                .opacity(isEnabled ? 1 : 0.45)
            }
            .buttonStyle(.plain)
            .disabled(!isEnabled)
            if !hidesLabel {
                configuration.label
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            guard isEnabled else { return }
            configuration.isOn.toggle()
        }
        .accessibilityElement(children: .combine)
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) {
                configuration.label
            }
        }
    }
}

extension View {
    /// Uses Pesto's accented switch style on macOS 15 and the native system switch on macOS 26 and later.
    @ViewBuilder
    func pestoSwitchToggleStyle(compact: Bool = false) -> some View {
        if #available(macOS 26, *) {
            toggleStyle(.switch)
        } else {
            toggleStyle(PestoSwitchToggleStyle(compact: compact))
        }
    }

    /// Uses Pesto's accented checkbox style on macOS 15 and the native system checkbox on macOS 26 and later.
    @ViewBuilder
    func pestoCheckboxToggleStyle(hidesLabel: Bool = false) -> some View {
        if #available(macOS 26, *) {
            toggleStyle(.checkbox)
        } else {
            toggleStyle(PestoCheckboxToggleStyle(hidesLabel: hidesLabel))
        }
    }
}
#endif
