// SPDX-License-Identifier: MIT
import AppKit
import CoreGraphics

/// A QR code of a link for a phone's camera, drawn on the Mac in Pesto's colors: round basil dots and rounded position
/// squares on the garlic-cream ground of the installer window, with the Basil jar in the middle (ADR 0106). The code
/// stays dark on light in both appearances, as cameras expect, and uses the highest error correction so the jar
/// covering the middle modules never stops it reading. Nothing is fetched.
@MainActor
enum CompanionQRCode {
    private static let basilDeep = CGColor(srgbRed: 0x1F / 255, green: 0x55 / 255, blue: 0x34 / 255, alpha: 1)
    private static let basil = CGColor(srgbRed: 0x2F / 255, green: 0x7A / 255, blue: 0x49 / 255, alpha: 1)
    private static let creamTop = CGColor(srgbRed: 0xFA / 255, green: 0xF7 / 255, blue: 0xEE / 255, alpha: 1)
    private static let creamBottom = CGColor(srgbRed: 0xF6 / 255, green: 0xEF / 255, blue: 0xD9 / 255, alpha: 1)
    private static let pixelsPerPoint: CGFloat = 3
    /// The popover asks on every SwiftUI pass, and a drawing costs a Core Image context; there is one link today.
    private static var drawn: [String: NSImage] = [:]

    static func image(for url: URL, side: CGFloat) -> NSImage? {
        let key = "\(side) \(url.absoluteString)"
        if let image = drawn[key] { return image }
        let image = draw(url, side: side)
        if let image, drawn.count < 4 { drawn[key] = image }
        return image
    }

    private static func draw(_ url: URL, side: CGFloat) -> NSImage? {
        guard side > 0, let matrix = QRMatrix(message: Data(url.absoluteString.utf8)) else { return nil }
        let pixels = Int((side * pixelsPerPoint).rounded())
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let context = CGContext(
            data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.translateBy(x: 0, y: CGFloat(pixels))
        context.scaleBy(x: pixelsPerPoint, y: -pixelsPerPoint)
        draw(matrix, side: side, in: context)
        guard let image = context.makeImage() else { return nil }
        return NSImage(cgImage: image, size: NSSize(width: side, height: side))
    }

    /// Draws in points with the origin at the top left.
    private static func draw(_ matrix: QRMatrix, side: CGFloat, in context: CGContext) {
        let card = CGRect(x: 0, y: 0, width: side, height: side)
        drawGround(card, in: context)

        let margin = side * 0.1
        let module = (side - 2 * margin) / CGFloat(matrix.count)
        let logoModules = logoSpan(for: matrix.count)
        let logoStart = (matrix.count - logoModules) / 2
        let logoRange = logoStart..<logoStart + logoModules

        context.setFillColor(basilDeep)
        for row in 0..<matrix.count {
            for column in 0..<matrix.count where matrix.isDark(row: row, column: column) {
                guard !matrix.isFinder(row: row, column: column),
                      !(logoRange.contains(row) && logoRange.contains(column)) else { continue }
                let cell = CGRect(
                    x: margin + CGFloat(column) * module, y: margin + CGFloat(row) * module,
                    width: module, height: module
                )
                context.fillEllipse(in: cell.insetBy(dx: module * 0.07, dy: module * 0.07))
            }
        }

        let far = CGFloat(matrix.count - 7)
        for (row, column) in [(CGFloat(0), CGFloat(0)), (0, far), (far, 0)] {
            drawFinder(
                at: CGPoint(x: margin + column * module, y: margin + row * module), module: module, in: context
            )
        }

        let logoFrame = CGRect(
            x: margin + CGFloat(logoStart) * module, y: margin + CGFloat(logoStart) * module,
            width: CGFloat(logoModules) * module, height: CGFloat(logoModules) * module
        )
        drawLogo(in: logoFrame, module: module, context: context)
    }

    /// An odd number of modules, about a quarter of the code's width, well inside what level H restores.
    private static func logoSpan(for count: Int) -> Int {
        let span = Int((CGFloat(count) * 0.24).rounded())
        return span.isMultiple(of: 2) ? span + 1 : span
    }

    private static func drawGround(_ card: CGRect, in context: CGContext) {
        let shape = CGPath(
            roundedRect: card, cornerWidth: card.width * 0.1, cornerHeight: card.width * 0.1, transform: nil
        )
        context.saveGState()
        context.addPath(shape)
        context.clip()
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
            x: -card.width * 0.22,
            y: card.height * 0.62,
            width: card.width * 0.6,
            height: card.width * 0.6
        ))
        context.setFillColor(CGColor(srgbRed: 0xC9 / 255, green: 0xA2 / 255, blue: 0x27 / 255, alpha: 0.1))
        context.fillEllipse(in: CGRect(
            x: card.width * 0.68,
            y: -card.width * 0.2,
            width: card.width * 0.5,
            height: card.width * 0.5
        ))
        let stem = CGPoint(x: card.midX, y: card.height * 0.955)
        for angle in [-.pi + 0.38, -0.38] {
            drawLeaf(at: stem, angle: angle, length: card.width * 0.07, in: context)
        }
        context.restoreGState()
        context.setStrokeColor(basil.copy(alpha: 0.18) ?? basil)
        context.setLineWidth(1)
        context.addPath(CGPath(
            roundedRect: card.insetBy(dx: 0.5, dy: 0.5), cornerWidth: card.width * 0.1 - 0.5,
            cornerHeight: card.width * 0.1 - 0.5, transform: nil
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

    private static func drawLogo(in frame: CGRect, module: CGFloat, context: CGContext) {
        let plate = frame.insetBy(dx: module * 0.2, dy: module * 0.2)
        context.setFillColor(creamTop)
        context.addPath(CGPath(
            roundedRect: plate, cornerWidth: plate.width * 0.28, cornerHeight: plate.width * 0.28, transform: nil
        ))
        context.fillPath()
        let jar = NSImage(named: "AppIconBasil")
        guard let icon = jar?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
        let iconFrame = plate.insetBy(dx: -plate.width * 0.04, dy: -plate.width * 0.04)
        context.saveGState()
        context.translateBy(x: iconFrame.minX, y: iconFrame.maxY)
        context.scaleBy(x: 1, y: -1)
        context.interpolationQuality = .high
        context.draw(icon, in: CGRect(origin: .zero, size: iconFrame.size))
        context.restoreGState()
    }
}
