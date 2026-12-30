// SPDX-License-Identifier: MIT
import SwiftUI

/// Pesto's chip on the ground, as the Mac's `PestoChip` draws it: a light wash of the accent (or the collection's
/// color), stronger and outlined when chosen, with a check mark when Differentiate Without Color is on.
public struct MobileChipStyle: ButtonStyle {
    public static let horizontalInset: CGFloat = 12

    public let isActive: Bool
    public let tint: Color?
    public var isDimmed = false
    public var chipHeight: CGFloat = 34
    public var touchMinimum: CGFloat? = TouchTarget.minimum
    public var usesGlass = false
    @Environment(\.pestoAccent) private var accent
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var systemReduceTransparency
    @Environment(\.reduceTransparencyOverride) private var reduceTransparencyOverride

    public init(
        isActive: Bool,
        tint: Color?,
        isDimmed: Bool = false,
        chipHeight: CGFloat = 34,
        touchMinimum: CGFloat? = TouchTarget.minimum,
        usesGlass: Bool = false
    ) {
        self.isActive = isActive
        self.tint = tint
        self.isDimmed = isDimmed
        self.chipHeight = chipHeight
        self.touchMinimum = touchMinimum
        self.usesGlass = usesGlass
    }

    private var reduceTransparency: Bool {
        reduceTransparencyOverride ?? systemReduceTransparency
    }

    public func makeBody(configuration: Configuration) -> some View {
        let activeColor = tint ?? accent
        let fillColor = tint ?? accent
        let fill = isActive ? 0.25 : configuration.isPressed ? 0.18 : 0.10
        let label = configuration.label
            .font(.subheadline.weight(.medium))
            .padding(.horizontal, Self.horizontalInset)
            .frame(minHeight: chipHeight)
        return Group {
            if #available(iOS 26, *), usesGlass, !reduceTransparency {
                label
                    .background(
                        isActive
                            ? AnyShapeStyle(activeColor.opacity(0.24))
                            : tint.map { AnyShapeStyle($0.opacity(0.10)) } ?? AnyShapeStyle(.clear),
                        in: .capsule
                    )
                    .overlay(Capsule().strokeBorder(
                        activeColor.opacity(
                            isActive ? 0.55 : contrast == .increased ? 0.45 : (tint != nil ? 0.20 : 0)
                        ),
                        lineWidth: 0.75
                    ))
                    .glassEffect(.regular.interactive(), in: .capsule)
            } else {
                label
                    .background(Capsule().fill(fillColor.opacity(fill)))
                    .background {
                        if usesGlass {
                            Capsule().fill(Color.opaqueSurface)
                        }
                    }
                    .overlay(Capsule().strokeBorder(
                        activeColor.opacity(
                            isActive ? 0.5 : contrast == .increased ? 0.45 : (tint != nil ? 0.20 : 0)
                        ),
                        lineWidth: 0.5
                    ))
            }
        }
        .foregroundStyle(isActive || contrast == .increased ? Color.primary : Color.primary.opacity(0.8))
        .opacity(isDimmed ? 0.5 : 1)
        .frame(minWidth: touchMinimum, minHeight: touchMinimum)
        .contentShape(.rect)
    }
}
