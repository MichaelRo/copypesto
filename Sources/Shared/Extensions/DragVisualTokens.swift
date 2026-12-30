// SPDX-License-Identifier: MIT
import CoreGraphics

/// Shared cross-platform visual grammar for Pesto's drag-and-drop surfaces (macOS, iPhone, iPad).
/// Keeps source dimming, drop-target lift/tint rings, and insertion-bar density consistent across platforms while
/// letting platform-native lift platters, haptics, and windowing mechanics stay idiomatic.
public enum DragVisualTokens {
    public static let sourceDimmedOpacity: Double = 0.35
    public static let targetScale: CGFloat = 1.04
    public static let targetFillOpacity: Double = 0.28
    public static let targetBorderWidth: CGFloat = 2
    public static let cardInsertionVerticalInset: CGFloat = 8

    #if os(macOS)
    public static let insertionBarWidth: CGFloat = 2.5
    public static let chipInsertionHeight: CGFloat = 20
    public static let insertionGlowRadius: CGFloat = 0
    #else
    public static let insertionBarWidth: CGFloat = 3
    public static let chipInsertionHeight: CGFloat = 24
    public static let insertionGlowRadius: CGFloat = 2
    #endif
}
