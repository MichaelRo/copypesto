// SPDX-License-Identifier: MIT
import AppKit
import PestoCore

/// The menu bar's jar images (ADR 0101). They are drawn for 18 pt, 18 px at 1x and 36 px at 2x, so they are shown at
/// that size and never stretched.
enum StatusItemGlyph {
    static let sizeInPoints: CGFloat = 18

    static let standing = "MenuBarIcon"
    static let hidden = "MenuBarIconHidden"
    static let locked = "MenuBarIconLocked"
    static let paused = "MenuBarIconPaused"

    static func captureName(for frame: MenuBarLidLift.Frame) -> String? {
        switch frame {
        case .rising: "MenuBarIconCapture1"
        case .peak: "MenuBarIconCapture2"
        case .settling: "MenuBarIconCapture3"
        case .rest: nil
        }
    }

    /// The asset as a template image 18 pt square, or a system symbol if the asset is missing.
    @MainActor
    static func image(named name: String, fallbackSymbol: String, description: String) -> NSImage? {
        let image: NSImage?
        if let glyph = NSImage(named: name)?.copy() as? NSImage {
            glyph.size = NSSize(width: sizeInPoints, height: sizeInPoints)
            image = glyph
        } else {
            image = NSImage(systemSymbolName: fallbackSymbol, accessibilityDescription: description)
        }
        image?.isTemplate = true
        return image
    }
}
