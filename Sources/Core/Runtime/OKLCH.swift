// SPDX-License-Identifier: MIT
import Foundation

/// A color in OKLCH: perceptual lightness (0–1), chroma and hue in degrees.
struct OKLCH {
    let lightness: Double
    let chroma: Double
    let hue: Double

    var isVivid: Bool {
        chroma >= 0.035 && lightness >= 0.25 && lightness <= 0.93
    }

    init?(hex: String) {
        let digits = hex.hasPrefix("#") ? hex.dropFirst() : Substring(hex)
        guard digits.count == 6, let value = UInt32(digits, radix: 16) else { return nil }
        func linear(_ shift: UInt32) -> Double {
            let channel = Double((value >> shift) & 0xFF) / 255
            return channel <= 0.04045 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
        }
        let (r, g, b) = (linear(16), linear(8), linear(0))
        let lCone = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
        let mCone = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
        let sCone = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
        lightness = 0.2104542553 * lCone + 0.7936177850 * mCone - 0.0040720468 * sCone
        let a = 1.9779984951 * lCone - 2.4285922050 * mCone + 0.4505937099 * sCone
        let b2 = 0.0259040371 * lCone + 0.7827717662 * mCone - 0.8086757660 * sCone
        chroma = (a * a + b2 * b2).squareRoot()
        hue = (atan2(b2, a) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
    }

    init(lightness: Double, chroma: Double, hue: Double) {
        self.lightness = lightness
        self.chroma = chroma
        self.hue = hue
    }

    /// `RRGGBB`, clipped into the sRGB gamut.
    var hex: String {
        let radians = hue * .pi / 180
        let a = chroma * cos(radians)
        let b = chroma * sin(radians)
        let lCone = pow(lightness + 0.3963377774 * a + 0.2158037573 * b, 3)
        let mCone = pow(lightness - 0.1055613458 * a - 0.0638541728 * b, 3)
        let sCone = pow(lightness - 0.0894841775 * a - 1.2914855480 * b, 3)
        let linear = [
            4.0767416621 * lCone - 3.3077115913 * mCone + 0.2309699292 * sCone,
            -1.2684380046 * lCone + 2.6097574011 * mCone - 0.3413193965 * sCone,
            -0.0041960863 * lCone - 0.7034186147 * mCone + 1.7076147010 * sCone
        ]
        let bytes = linear.map { value -> Int in
            let clipped = min(max(value, 0), 1)
            let gamma = clipped <= 0.0031308 ? 12.92 * clipped : 1.055 * pow(clipped, 1 / 2.4) - 0.055
            return Int((gamma * 255).rounded())
        }
        return String(format: "%02X%02X%02X", bytes[0], bytes[1], bytes[2])
    }
}
