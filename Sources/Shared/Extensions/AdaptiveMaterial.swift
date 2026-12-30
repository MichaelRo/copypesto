// SPDX-License-Identifier: MIT
#if os(macOS)
import AppKit
#else
import UIKit
#endif
import SwiftUI

/// Reduce-Transparency-aware replacements for `.ultraThinMaterial`.
///
/// System materials (`.ultraThinMaterial`) and Liquid Glass (`.glassEffect`) already respond
/// to the accessibility "Reduce Transparency" setting. Pesto's own low-opacity fills and the
/// mesh-glow backdrop do not, so translucent panels can still leave text hard to read over a
/// busy desktop when a user asks for reduced transparency (or dials up macOS 26+'s transparency
/// intensity). These helpers swap the material for an opaque, theme-aware surface in that case,
/// keeping every translucent surface legible with one shared decision point.
public extension Color {
    /// Opaque, theme-adaptive stand-in for a frosted panel when transparency is reduced.
    static var opaqueSurface: Color {
        #if os(macOS)
        Color(nsColor: .windowBackgroundColor)
        #else
        Color(uiColor: .systemBackground)
        #endif
    }
}

public extension EnvironmentValues {
    /// Preview/test-only override for the reduced-transparency branch below.
    ///
    /// SwiftUI exposes `\.accessibilityReduceTransparency` as a read-only `KeyPath` (it reads
    /// live system state directly), so it cannot be injected via `.environment(\.accessibilityReduceTransparency,
    /// _)` the way ordinary environment values can. This override key is a normal writable entry
    /// that snapshot tests set instead, letting them force the opaque-fallback path without
    /// touching System Settings. Production code never sets it.
    @Entry var reduceTransparencyOverride: Bool?
    /// Whether the shelf is drawn on glass, set once at each shelf root so a card never reads the setting. Nil outside
    /// a shelf (a snapshot, a preview), where a card keeps its glass-friendly fill.
    @Entry var shelfDrawsGlass: Bool?
}

public extension View {
    /// `.background(.ultraThinMaterial)`, or an opaque surface under Reduce Transparency.
    func adaptiveMaterialBackground() -> some View {
        modifier(AdaptiveMaterialBackground(shape: nil))
    }

    /// `.background(.ultraThinMaterial, in: shape)`, or an opaque surface under Reduce Transparency.
    func adaptiveMaterialBackground(in shape: some Shape) -> some View {
        modifier(AdaptiveMaterialBackground(shape: AnyShape(shape)))
    }
}

public extension Shape {
    /// A flat translucent fill for a card that sits on the shelf's glass. A card on its own blur costs a backdrop
    /// sample per card per frame while the row scrolls; this is one colour, and the shelf behind already blurs.
    func adaptiveCardFill() -> some View {
        AdaptiveCardFill(shape: self)
    }

    /// `fill(.ultraThinMaterial)`, or an opaque surface fill under Reduce Transparency.
    func adaptiveMaterialFill() -> some View {
        AdaptiveMaterialFill(shape: self)
    }
}

private struct AdaptiveMaterialBackground: ViewModifier {
    let shape: AnyShape?
    @Environment(\.accessibilityReduceTransparency) private var systemReduceTransparency
    @Environment(\.reduceTransparencyOverride) private var reduceTransparencyOverride

    private var reduceTransparency: Bool {
        reduceTransparencyOverride ?? systemReduceTransparency
    }

    func body(content: Content) -> some View {
        switch (shape, reduceTransparency) {
        case let (shape?, true): content.background(Color.opaqueSurface, in: shape)
        case let (shape?, false): content.background(.ultraThinMaterial, in: shape)
        case (nil, true): content.background(Color.opaqueSurface)
        case (nil, false): content.background(.ultraThinMaterial)
        }
    }
}

private struct AdaptiveMaterialFill<S: Shape>: View {
    let shape: S
    @Environment(\.accessibilityReduceTransparency) private var systemReduceTransparency
    @Environment(\.reduceTransparencyOverride) private var reduceTransparencyOverride

    private var reduceTransparency: Bool {
        reduceTransparencyOverride ?? systemReduceTransparency
    }

    var body: some View {
        shape.fill(
            reduceTransparency
                ? AnyShapeStyle(Color.opaqueSurface)
                : AnyShapeStyle(.ultraThinMaterial)
        )
    }
}

private struct AdaptiveCardFill<S: Shape>: View {
    let shape: S
    @Environment(\.accessibilityReduceTransparency) private var systemReduceTransparency
    @Environment(\.reduceTransparencyOverride) private var reduceTransparencyOverride
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.shelfDrawsGlass) private var shelfDrawsGlass
    @Environment(\.pestoCardFill) private var solidCardFill

    private var reduceTransparency: Bool {
        reduceTransparencyOverride ?? systemReduceTransparency
    }

    /// On a plain shelf ground a light card is opaque white: 0.58 white over a ground that is already near white
    /// would only grey it.
    private var lightOpacity: Double {
        shelfDrawsGlass == false ? 1 : 0.58
    }

    /// Inside a shelf the ground is already opaque (solid, or glass turned solid by Reduce Transparency), so the card
    /// keeps the solid shelf's recipe; the system's window grey is only for a card drawn outside a shelf.
    private var usesSystemSurface: Bool {
        reduceTransparency && shelfDrawsGlass != false
    }

    var body: some View {
        if shelfDrawsGlass == false, let solidCardFill {
            shape.fill(solidCardFill)
        } else {
            shape.fill(
                usesSystemSurface
                    ? Color.opaqueSurface
                    : Color.white.opacity(colorScheme == .dark ? 0.10 : lightOpacity)
            )
        }
    }
}
