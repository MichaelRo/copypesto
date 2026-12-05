// SPDX-License-Identifier: MIT
#if DEBUG
import ImageIO
import UIKit
import UniformTypeIdentifiers

/// Square (`720×720`) editorial illustrations for the iOS App Store `.marketing` seed, sized to fill iOS cards
/// edge-to-edge without gray letterboxing while leaving the bottom `96 px` clear for the card foot pill.
enum MobileSeedArt {
    static func twoColorGIF() -> Data? {
        let output = NSMutableData()
        let type = UTType.gif.identifier as CFString
        guard let destination = CGImageDestinationCreateWithData(output, type, 2, nil) else { return nil }
        CGImageDestinationSetProperties(destination, [
            kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]
        ] as CFDictionary)
        for color in [UIColor.magenta, .green] {
            let image = UIGraphicsImageRenderer(size: CGSize(width: 100, height: 100)).image { context in
                color.setFill()
                context.fill(CGRect(x: 0, y: 0, width: 100, height: 100))
            }
            guard let frame = image.cgImage else { return nil }
            CGImageDestinationAddImage(destination, frame, [
                kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 0.4]
            ] as CFDictionary)
        }
        return CGImageDestinationFinalize(destination) ? output as Data : nil
    }

    static func boardingPass() -> Data {
        let size = CGSize(width: 720, height: 720)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).pngData { ctx in
            let cg = ctx.cgContext
            UIColor(red: 0.984, green: 0.973, blue: 0.941, alpha: 1).setFill()
            cg.fill(CGRect(origin: .zero, size: size))

            drawBoardingPassHeader(in: cg)
            drawBoardingPassRoute(in: cg)
            drawBoardingPassTearLine(in: cg)
            drawBoardingPassGateAndSeat(in: cg)
            drawBoardingPassBarcode(in: cg)
        }
    }

    static func pestoJar() -> Data {
        let size = CGSize(width: 720, height: 720)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).pngData { ctx in
            let cg = ctx.cgContext
            drawJarBackground(in: cg, size: size)
            drawBasilLeaves(in: cg)
            drawJarBody(in: cg)
            drawJarLabel(in: cg)
            drawJarLid(in: cg)
        }
    }

    private static func drawBoardingPassHeader(in cg: CGContext) {
        UIColor(red: 0.169, green: 0.357, blue: 0.220, alpha: 1).setFill()
        cg.fill(CGRect(x: 0, y: 0, width: 720, height: 170))
        UIColor(red: 0.216, green: 0.435, blue: 0.275, alpha: 0.45).setFill()
        cg.fill(CGRect(x: 0, y: 0, width: 720, height: 64))

        ("BOARDING PASS" as NSString).draw(at: CGPoint(x: 48, y: 40), withAttributes: [
            .font: UIFont.systemFont(ofSize: 22, weight: .semibold),
            .foregroundColor: UIColor(red: 0.784, green: 0.878, blue: 0.808, alpha: 1),
            .kern: 2.2
        ])
        ("Flight PS 404" as NSString).draw(at: CGPoint(x: 48, y: 78), withAttributes: [
            .font: UIFont.systemFont(ofSize: 46, weight: .bold),
            .foregroundColor: UIColor.white
        ])

        let plane = UIBezierPath()
        plane.move(to: CGPoint(x: 632, y: 76))
        plane.addLine(to: CGPoint(x: 564, y: 102))
        plane.addLine(to: CGPoint(x: 582, y: 112))
        plane.addLine(to: CGPoint(x: 576, y: 132))
        plane.addLine(to: CGPoint(x: 594, y: 118))
        plane.addLine(to: CGPoint(x: 616, y: 126))
        plane.close()
        UIColor(red: 0.902, green: 0.949, blue: 0.914, alpha: 1).setFill()
        plane.fill()
    }

    private static func drawBoardingPassRoute(in cg: CGContext) {
        let ink = UIColor(red: 0.122, green: 0.137, blue: 0.125, alpha: 1)
        let muted = UIColor(red: 0.408, green: 0.451, blue: 0.420, alpha: 1)
        ("TLV" as NSString).draw(at: CGPoint(x: 48, y: 204), withAttributes: [
            .font: UIFont.systemFont(ofSize: 68, weight: .heavy), .foregroundColor: ink
        ])
        ("Tel Aviv" as NSString).draw(at: CGPoint(x: 50, y: 286), withAttributes: [
            .font: UIFont.systemFont(ofSize: 24, weight: .medium), .foregroundColor: muted
        ])
        ("GOA" as NSString).draw(at: CGPoint(x: 492, y: 204), withAttributes: [
            .font: UIFont.systemFont(ofSize: 68, weight: .heavy), .foregroundColor: ink
        ])
        ("Genoa" as NSString).draw(at: CGPoint(x: 494, y: 286), withAttributes: [
            .font: UIFont.systemFont(ofSize: 24, weight: .medium), .foregroundColor: muted
        ])

        cg.saveGState()
        cg.setStrokeColor(UIColor(red: 0.722, green: 0.769, blue: 0.733, alpha: 1).cgColor)
        cg.setLineWidth(4)
        cg.setLineDash(phase: 0, lengths: [10, 10])
        cg.move(to: CGPoint(x: 224, y: 252))
        cg.addLine(to: CGPoint(x: 462, y: 252))
        cg.strokePath()
        cg.restoreGState()

        UIColor(red: 0.784, green: 0.353, blue: 0.196, alpha: 1).setFill()
        cg.fillEllipse(in: CGRect(x: 334, y: 242, width: 20, height: 20))
    }

    private static func drawBoardingPassTearLine(in cg: CGContext) {
        let notchColor = UIColor(red: 0.898, green: 0.882, blue: 0.839, alpha: 1)
        notchColor.setFill()
        cg.fillEllipse(in: CGRect(x: -22, y: 342, width: 44, height: 44))
        cg.fillEllipse(in: CGRect(x: 698, y: 342, width: 44, height: 44))

        cg.saveGState()
        cg.setStrokeColor(UIColor(red: 0.831, green: 0.812, blue: 0.761, alpha: 1).cgColor)
        cg.setLineWidth(3)
        cg.setLineDash(phase: 0, lengths: [10, 10])
        cg.move(to: CGPoint(x: 36, y: 364))
        cg.addLine(to: CGPoint(x: 684, y: 364))
        cg.strokePath()
        cg.restoreGState()
    }

    private static func drawBoardingPassGateAndSeat(in _: CGContext) {
        let muted = UIColor(red: 0.408, green: 0.451, blue: 0.420, alpha: 1)
        let ink = UIColor(red: 0.122, green: 0.137, blue: 0.125, alpha: 1)
        ("GATE" as NSString).draw(at: CGPoint(x: 48, y: 396), withAttributes: [
            .font: UIFont.systemFont(ofSize: 20, weight: .semibold), .foregroundColor: muted, .kern: 1.5
        ])
        let pill = UIBezierPath(roundedRect: CGRect(x: 48, y: 428, width: 256, height: 78), cornerRadius: 16)
        UIColor(red: 0.902, green: 0.941, blue: 0.910, alpha: 1).setFill()
        pill.fill()
        ("Gate B7" as NSString).draw(at: CGPoint(x: 68, y: 438), withAttributes: [
            .font: UIFont.systemFont(ofSize: 48, weight: .bold), .foregroundColor: ink
        ])

        ("SEAT" as NSString).draw(at: CGPoint(x: 420, y: 396), withAttributes: [
            .font: UIFont.systemFont(ofSize: 20, weight: .semibold), .foregroundColor: muted, .kern: 1.5
        ])
        ("14A" as NSString).draw(at: CGPoint(x: 420, y: 428), withAttributes: [
            .font: UIFont.systemFont(ofSize: 48, weight: .bold), .foregroundColor: ink
        ])
        ("Extra basil" as NSString).draw(at: CGPoint(x: 534, y: 448), withAttributes: [
            .font: UIFont.systemFont(ofSize: 22, weight: .semibold),
            .foregroundColor: UIColor(red: 0.247, green: 0.490, blue: 0.306, alpha: 1)
        ])
    }

    private static func drawBoardingPassBarcode(in cg: CGContext) {
        UIColor(red: 0.122, green: 0.137, blue: 0.125, alpha: 1).setFill()
        let widths: [CGFloat] = [
            6, 12, 4, 8, 14, 4, 10, 6, 4, 12, 8, 4, 14, 6, 10, 4, 8, 12, 6, 4, 10,
            14, 4, 8, 6, 12, 4, 10, 6, 8, 14, 4, 10, 6, 12, 4, 8, 10, 6, 14, 4, 8
        ]
        var x: CGFloat = 48
        for (idx, width) in widths.enumerated() where x + width <= 672 {
            cg.fill(CGRect(x: x, y: 516, width: width, height: 56))
            x += width + (idx.isMultiple(of: 3) ? 9 : 6)
        }
    }

    static func linkPreview() -> Data {
        let size = CGSize(width: 720, height: 720)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).pngData { ctx in
            let cg = ctx.cgContext
            let cs = CGColorSpaceCreateDeviceRGB()
            let bgColors = [
                UIColor(red: 0.965, green: 0.961, blue: 0.929, alpha: 1).cgColor,
                UIColor(red: 0.914, green: 0.925, blue: 0.882, alpha: 1).cgColor
            ] as CFArray
            if let grad = CGGradient(colorsSpace: cs, colors: bgColors, locations: [0, 1]) {
                cg.drawLinearGradient(grad, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
            }

            UIColor(red: 0.247, green: 0.490, blue: 0.306, alpha: 1).setFill()
            cg.fill(CGRect(x: 0, y: 0, width: 720, height: 156))

            ("COPYPESTO.NET" as NSString).draw(at: CGPoint(x: 48, y: 42), withAttributes: [
                .font: UIFont.systemFont(ofSize: 22, weight: .semibold),
                .foregroundColor: UIColor(red: 0.820, green: 0.902, blue: 0.839, alpha: 1),
                .kern: 2.0
            ])
            ("User Guide" as NSString).draw(at: CGPoint(x: 48, y: 78), withAttributes: [
                .font: UIFont.systemFont(ofSize: 42, weight: .bold),
                .foregroundColor: UIColor.white
            ])

            drawLinkPreviewGrid(in: cg)
        }
    }

    private static func drawLinkPreviewGrid(in _: CGContext) {
        // Mini 2x2 card grid motif in the middle band (clear of bottom 200px overlay)
        let cards: [(CGRect, UIColor)] = [
            (CGRect(x: 48, y: 204, width: 296, height: 132), UIColor.white),
            (
                CGRect(x: 376, y: 204, width: 296, height: 132),
                UIColor(red: 0.247, green: 0.490, blue: 0.306, alpha: 0.16)
            ),
            (
                CGRect(x: 48, y: 360, width: 296, height: 132),
                UIColor(red: 0.784, green: 0.353, blue: 0.196, alpha: 0.15)
            ),
            (CGRect(x: 376, y: 360, width: 296, height: 132), UIColor.white)
        ]
        for (rect, fill) in cards {
            let path = UIBezierPath(roundedRect: rect, cornerRadius: 20)
            fill.setFill()
            path.fill()
            UIColor(red: 0.122, green: 0.137, blue: 0.125, alpha: 0.08).setStroke()
            path.lineWidth = 2
            path.stroke()
        }

        let titleAttr: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 24, weight: .semibold),
            .foregroundColor: UIColor(red: 0.122, green: 0.137, blue: 0.125, alpha: 1)
        ]
        let subAttr: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 20, weight: .regular),
            .foregroundColor: UIColor(red: 0.408, green: 0.451, blue: 0.420, alpha: 1)
        ]
        ("Quick Search" as NSString).draw(at: CGPoint(x: 72, y: 232), withAttributes: titleAttr)
        ("Find text, colors & OCR" as NSString).draw(at: CGPoint(x: 72, y: 268), withAttributes: subAttr)

        ("Snippets" as NSString).draw(at: CGPoint(x: 400, y: 232), withAttributes: titleAttr)
        ("Fill blanks on paste" as NSString).draw(at: CGPoint(x: 400, y: 268), withAttributes: subAttr)

        ("Folder Sync" as NSString).draw(at: CGPoint(x: 72, y: 388), withAttributes: titleAttr)
        ("Encrypted across devices" as NSString).draw(at: CGPoint(x: 72, y: 424), withAttributes: subAttr)

        ("Keyboard" as NSString).draw(at: CGPoint(x: 400, y: 388), withAttributes: titleAttr)
        ("Paste in any app" as NSString).draw(at: CGPoint(x: 400, y: 424), withAttributes: subAttr)
    }

    private static func drawJarBackground(in cg: CGContext, size: CGSize) {
        let cs = CGColorSpaceCreateDeviceRGB()
        let topColors = [
            UIColor(red: 0.965, green: 0.933, blue: 0.859, alpha: 1).cgColor,
            UIColor(red: 0.929, green: 0.878, blue: 0.769, alpha: 1).cgColor
        ] as CFArray
        if let grad = CGGradient(colorsSpace: cs, colors: topColors, locations: [0, 1]) {
            cg.drawLinearGradient(grad, start: .zero, end: CGPoint(x: 0, y: 500), options: [])
        }
        let tableColors = [
            UIColor(red: 0.847, green: 0.545, blue: 0.416, alpha: 1).cgColor,
            UIColor(red: 0.784, green: 0.455, blue: 0.322, alpha: 1).cgColor
        ] as CFArray
        if let grad = CGGradient(colorsSpace: cs, colors: tableColors, locations: [0, 1]) {
            cg.saveGState()
            cg.clip(to: CGRect(x: 0, y: 496, width: size.width, height: size.height - 496))
            cg.drawLinearGradient(
                grad, start: CGPoint(x: 0, y: 496), end: CGPoint(x: 0, y: size.height), options: []
            )
            cg.restoreGState()
        }
        UIColor(red: 0.361, green: 0.188, blue: 0.118, alpha: 0.22).setFill()
        cg.fillEllipse(in: CGRect(x: 186, y: 534, width: 348, height: 52))
    }

    private static func drawBasilLeaves(in cg: CGContext) {
        func leaf(center: CGPoint, angle: CGFloat, scale: CGFloat, hexColor: UIColor) {
            cg.saveGState()
            cg.translateBy(x: center.x, y: center.y)
            cg.rotate(by: angle)
            cg.scaleBy(x: scale, y: scale)
            let path = UIBezierPath()
            path.move(to: CGPoint(x: 0, y: 65))
            path.addCurve(
                to: CGPoint(x: 0, y: -65),
                controlPoint1: CGPoint(x: 54, y: 24),
                controlPoint2: CGPoint(x: 42, y: -38)
            )
            path.addCurve(
                to: CGPoint(x: 0, y: 65),
                controlPoint1: CGPoint(x: -42, y: -38),
                controlPoint2: CGPoint(x: -54, y: 24)
            )
            hexColor.setFill()
            path.fill()
            UIColor(red: 0.659, green: 0.820, blue: 0.698, alpha: 0.75).setStroke()
            let vein = UIBezierPath()
            vein.move(to: CGPoint(x: 0, y: 52))
            vein.addLine(to: CGPoint(x: 0, y: -48))
            vein.lineWidth = 3
            vein.stroke()
            cg.restoreGState()
        }
        leaf(
            center: CGPoint(x: 528, y: 274),
            angle: 0.58,
            scale: 1.15,
            hexColor: UIColor(red: 0.180, green: 0.416, blue: 0.243, alpha: 1)
        )
        leaf(
            center: CGPoint(x: 554, y: 340),
            angle: 1.05,
            scale: 0.92,
            hexColor: UIColor(red: 0.294, green: 0.561, blue: 0.357, alpha: 1)
        )
    }

    private static func drawJarBody(in cg: CGContext) {
        let bodyRect = CGRect(x: 200, y: 224, width: 320, height: 332)
        let bodyPath = UIBezierPath(roundedRect: bodyRect, cornerRadius: 56)
        cg.saveGState()
        bodyPath.addClip()
        let cs = CGColorSpaceCreateDeviceRGB()
        let colors = [
            UIColor(red: 0.310, green: 0.569, blue: 0.369, alpha: 1).cgColor,
            UIColor(red: 0.247, green: 0.490, blue: 0.306, alpha: 1).cgColor,
            UIColor(red: 0.184, green: 0.388, blue: 0.235, alpha: 1).cgColor
        ] as CFArray
        if let grad = CGGradient(colorsSpace: cs, colors: colors, locations: [0, 0.55, 1]) {
            cg.drawLinearGradient(grad, start: CGPoint(x: 200, y: 224), end: CGPoint(x: 520, y: 556), options: [])
        }
        struct JarSpeck {
            let x: CGFloat
            let y: CGFloat
            let radius: CGFloat
            let isNut: Bool
        }
        let specks: [JarSpeck] = [
            .init(x: 256, y: 268, radius: 12, isNut: true),
            .init(x: 412, y: 274, radius: 10, isNut: false),
            .init(x: 318, y: 294, radius: 9, isNut: true),
            .init(x: 464, y: 312, radius: 11, isNut: false),
            .init(x: 238, y: 336, radius: 10, isNut: false),
            .init(x: 482, y: 488, radius: 12, isNut: true),
            .init(x: 254, y: 504, radius: 14, isNut: false),
            .init(x: 344, y: 514, radius: 10, isNut: true),
            .init(x: 418, y: 508, radius: 11, isNut: false),
            .init(x: 296, y: 250, radius: 8, isNut: false),
            .init(x: 382, y: 256, radius: 11, isNut: true),
            .init(x: 458, y: 260, radius: 9, isNut: true)
        ]
        for speck in specks {
            let color = speck.isNut
                ? UIColor(red: 0.937, green: 0.890, blue: 0.761, alpha: 0.85)
                : UIColor(red: 0.129, green: 0.278, blue: 0.169, alpha: 0.7)
            color.setFill()
            cg.fillEllipse(in: CGRect(x: speck.x, y: speck.y, width: speck.radius, height: speck.radius))
        }
        UIColor(white: 1, alpha: 0.26).setFill()
        UIBezierPath(roundedRect: CGRect(x: 222, y: 254, width: 22, height: 266), cornerRadius: 11).fill()
        cg.restoreGState()
    }

    private static func drawJarLabel(in _: CGContext) {
        let labelRect = CGRect(x: 236, y: 338, width: 248, height: 136)
        let labelPath = UIBezierPath(roundedRect: labelRect, cornerRadius: 14)
        UIColor(red: 0.980, green: 0.969, blue: 0.933, alpha: 1).setFill()
        labelPath.fill()

        let inner = UIBezierPath(roundedRect: labelRect.insetBy(dx: 8, dy: 8), cornerRadius: 9)
        UIColor(red: 0.247, green: 0.490, blue: 0.306, alpha: 0.45).setStroke()
        inner.lineWidth = 2
        inner.stroke()

        let style = NSMutableParagraphStyle()
        style.alignment = .center
        ("GENOA" as NSString).draw(in: CGRect(x: 244, y: 360, width: 232, height: 30), withAttributes: [
            .font: UIFont.systemFont(ofSize: 20, weight: .semibold),
            .foregroundColor: UIColor(red: 0.408, green: 0.451, blue: 0.420, alpha: 1),
            .kern: 2.5,
            .paragraphStyle: style
        ])
        ("BASILICO" as NSString).draw(in: CGRect(x: 244, y: 392, width: 232, height: 46), withAttributes: [
            .font: UIFont.systemFont(ofSize: 34, weight: .bold),
            .foregroundColor: UIColor(red: 0.122, green: 0.137, blue: 0.125, alpha: 1),
            .kern: 1.2,
            .paragraphStyle: style
        ])
    }

    private static func drawJarLid(in cg: CGContext) {
        let lidRect = CGRect(x: 228, y: 158, width: 264, height: 62)
        let lidPath = UIBezierPath(roundedRect: lidRect, cornerRadius: 16)
        UIColor(red: 0.851, green: 0.714, blue: 0.459, alpha: 1).setFill()
        lidPath.fill()
        UIColor(red: 0.722, green: 0.576, blue: 0.322, alpha: 1).setFill()
        cg.fill(CGRect(x: 234, y: 208, width: 252, height: 12))
    }
}
#endif
