// SPDX-License-Identifier: MIT
import CoreGraphics
import Foundation

/// A QR code in Pesto's colors, drawn with Core Graphics so the Mac and the iPhone share it: round basil dots and
/// rounded position squares on a garlic-cream card, the Basil jar in the middle (ADR 0106, ADR 0121). The code is dark
/// on light in both appearances, as cameras expect, at the highest error correction so the jar never stops it reading.
/// In dark mode the card is dimmed a little, flat, with a hairline edge and no glows; the dots stay at least 7:1.
enum PestoQRCode {
    static let basilDeep = CGColor(srgbRed: 0x1F / 255, green: 0x55 / 255, blue: 0x34 / 255, alpha: 1)
    static let basil = CGColor(srgbRed: 0x2F / 255, green: 0x7A / 255, blue: 0x49 / 255, alpha: 1)
    static let creamTop = CGColor(srgbRed: 0xFA / 255, green: 0xF7 / 255, blue: 0xEE / 255, alpha: 1)
    static let creamBottom = CGColor(srgbRed: 0xF6 / 255, green: 0xEF / 255, blue: 0xD9 / 255, alpha: 1)
    /// The dark-mode card: the cream at 94%, the dimmest that keeps the dots at 7:1.
    static let dimmedCream = CGColor(srgbRed: 0xEB / 255, green: 0xE8 / 255, blue: 0xE0 / 255, alpha: 1)
    static let hairline = CGColor(srgbRed: 0xFA / 255, green: 0xF7 / 255, blue: 0xEE / 255, alpha: 0.12)

    struct Layout {
        let margin: CGFloat
        let module: CGFloat
        let logoModules: Int
        let logoStart: Int

        init(count: Int, side: CGFloat) {
            margin = side * 0.1
            module = (side - 2 * margin) / CGFloat(count)
            let span = Int((CGFloat(count) * 0.24).rounded())
            logoModules = span.isMultiple(of: 2) ? span + 1 : span
            logoStart = (count - logoModules) / 2
        }
    }

    /// `scale` pixels a point; `jar` is the app icon drawn in the middle, or a plain cream plate without one.
    static func image(message: Data, side: CGFloat, scale: CGFloat, dark: Bool, jar: CGImage?) -> CGImage? {
        guard side > 0, scale > 0, let matrix = QRMatrix(message: message) else { return nil }
        let pixels = Int((side * scale).rounded())
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let context = CGContext(
            data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.translateBy(x: 0, y: CGFloat(pixels))
        context.scaleBy(x: scale, y: -scale)
        draw(matrix, side: side, dark: dark, jar: jar, in: context)
        return context.makeImage()
    }

    /// The WCAG contrast of the dots against the card's lightest and darkest ground.
    static func contrast(dark: Bool) -> Double {
        let grounds = dark ? [dimmedCream] : [creamTop, creamBottom]
        let dots = luminance(basilDeep)
        return grounds.map { (luminance($0) + 0.05) / (dots + 0.05) }.min() ?? 0
    }

    private static func luminance(_ color: CGColor) -> Double {
        let parts = (color.components ?? []).prefix(3).map { value -> Double in
            let channel = Double(value)
            return channel <= 0.040_45 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
        }
        guard parts.count == 3 else { return 0 }
        return 0.2126 * parts[0] + 0.7152 * parts[1] + 0.0722 * parts[2]
    }

    /// Draws in points with the origin at the top left.
    private static func draw(_ matrix: QRMatrix, side: CGFloat, dark: Bool, jar: CGImage?, in context: CGContext) {
        let card = CGRect(x: 0, y: 0, width: side, height: side)
        drawGround(card, dark: dark, in: context)
        let layout = Layout(count: matrix.count, side: side)
        let module = layout.module
        let logoRange = layout.logoStart..<layout.logoStart + layout.logoModules

        context.setFillColor(basilDeep)
        for row in 0..<matrix.count {
            for column in 0..<matrix.count where matrix.isDark(row: row, column: column) {
                guard !matrix.isFinder(row: row, column: column),
                      !(logoRange.contains(row) && logoRange.contains(column)) else { continue }
                let cell = CGRect(
                    x: layout.margin + CGFloat(column) * module, y: layout.margin + CGFloat(row) * module,
                    width: module, height: module
                )
                context.fillEllipse(in: cell.insetBy(dx: module * 0.07, dy: module * 0.07))
            }
        }

        let far = CGFloat(matrix.count - 7)
        for (row, column) in [(CGFloat(0), CGFloat(0)), (0, far), (far, 0)] {
            drawFinder(
                at: CGPoint(x: layout.margin + column * module, y: layout.margin + row * module),
                module: module, in: context
            )
        }

        let start = layout.margin + CGFloat(layout.logoStart) * module
        let logoFrame = CGRect(
            x: start, y: start, width: CGFloat(layout.logoModules) * module,
            height: CGFloat(layout.logoModules) * module
        )
        drawLogo(in: logoFrame, module: module, dark: dark, jar: jar, context: context)
    }

    private static func drawGround(_ card: CGRect, dark: Bool, in context: CGContext) {
        let radius = card.width * 0.1
        let shape = CGPath(roundedRect: card, cornerWidth: radius, cornerHeight: radius, transform: nil)
        context.saveGState()
        context.addPath(shape)
        context.clip()
        if dark {
            context.setFillColor(dimmedCream)
            context.fill(card)
        } else {
            if let gradient = CGGradient(
                colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [creamTop, creamBottom] as CFArray,
                locations: [0, 1]
            ) {
                context.drawLinearGradient(
                    gradient, start: CGPoint(x: 0, y: card.minY), end: CGPoint(x: 0, y: card.maxY), options: []
                )
            }
            context.setFillColor(basil.copy(alpha: 0.06) ?? basil)
            context.fillEllipse(in: CGRect(
                x: -card.width * 0.22, y: card.height * 0.62, width: card.width * 0.6, height: card.width * 0.6
            ))
            context.setFillColor(CGColor(srgbRed: 0xC9 / 255, green: 0xA2 / 255, blue: 0x27 / 255, alpha: 0.1))
            context.fillEllipse(in: CGRect(
                x: card.width * 0.68, y: -card.width * 0.2, width: card.width * 0.5, height: card.width * 0.5
            ))
        }
        let stem = CGPoint(x: card.midX, y: card.height * 0.955)
        for angle in [-.pi + 0.38, -0.38] {
            drawLeaf(at: stem, angle: angle, length: card.width * 0.07, in: context)
        }
        context.restoreGState()
        context.setStrokeColor(dark ? hairline : basil.copy(alpha: 0.18) ?? basil)
        context.setLineWidth(1)
        context.addPath(CGPath(
            roundedRect: card.insetBy(dx: 0.5, dy: 0.5), cornerWidth: radius - 0.5, cornerHeight: radius - 0.5,
            transform: nil
        ))
        context.strokePath()
    }

    /// The installer window's basil leaf, a sprig of two under the code in the quiet zone, faint enough that a camera
    /// reads it as ground.
    private static func drawLeaf(at point: CGPoint, angle: CGFloat, length: CGFloat, in context: CGContext) {
        let width = length * 0.28
        let leaf = CGMutablePath()
        leaf.move(to: .zero)
        leaf.addCurve(
            to: CGPoint(x: length, y: 0), control1: CGPoint(x: length * 0.25, y: -width * 1.25),
            control2: CGPoint(x: length * 0.8, y: -width * 0.8)
        )
        leaf.addCurve(
            to: .zero, control1: CGPoint(x: length * 0.8, y: width * 0.8),
            control2: CGPoint(x: length * 0.25, y: width * 1.25)
        )
        context.saveGState()
        context.translateBy(x: point.x, y: point.y)
        context.rotate(by: angle)
        context.setFillColor(basil.copy(alpha: 0.28) ?? basil)
        context.addPath(leaf)
        context.fillPath()
        context.restoreGState()
    }

    private static func drawFinder(at origin: CGPoint, module: CGFloat, in context: CGContext) {
        let outer = CGRect(origin: origin, size: CGSize(width: module * 7, height: module * 7))
        let ring = outer.insetBy(dx: module / 2, dy: module / 2)
        context.setStrokeColor(basilDeep)
        context.setLineWidth(module)
        context.addPath(CGPath(
            roundedRect: ring, cornerWidth: module * 1.8, cornerHeight: module * 1.8, transform: nil
        ))
        context.strokePath()
        let eye = outer.insetBy(dx: module * 2, dy: module * 2)
        context.setFillColor(basil)
        context.addPath(CGPath(roundedRect: eye, cornerWidth: module, cornerHeight: module, transform: nil))
        context.fillPath()
    }

    private static func drawLogo(in frame: CGRect, module: CGFloat, dark: Bool, jar: CGImage?, context: CGContext) {
        let plate = frame.insetBy(dx: module * 0.2, dy: module * 0.2)
        context.setFillColor(dark ? dimmedCream : creamTop)
        context.addPath(CGPath(
            roundedRect: plate, cornerWidth: plate.width * 0.28, cornerHeight: plate.width * 0.28, transform: nil
        ))
        context.fillPath()
        guard let jar else { return }
        let iconFrame = plate.insetBy(dx: -plate.width * 0.04, dy: -plate.width * 0.04)
        context.saveGState()
        context.translateBy(x: iconFrame.minX, y: iconFrame.maxY)
        context.scaleBy(x: 1, y: -1)
        context.interpolationQuality = .high
        context.draw(jar, in: CGRect(origin: .zero, size: iconFrame.size))
        context.restoreGState()
    }
}
