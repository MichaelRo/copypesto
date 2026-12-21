// SPDX-License-Identifier: MIT
import SwiftUI

/// Deterministic tag chip color derived via 32-bit FNV-1a so the same tag keeps the same hue across launches.
enum TagColor {
    static func hue(for tag: String) -> Double {
        let hash = tag.utf8.reduce(UInt32(2_166_136_261)) { ($0 ^ UInt32($1)) &* 16_777_619 }
        return Double(hash & 0xFFFF) / 65_536.0
    }

    static func color(for tag: String) -> Color {
        Color(hue: hue(for: tag), saturation: 0.7, brightness: 0.85)
    }
}
