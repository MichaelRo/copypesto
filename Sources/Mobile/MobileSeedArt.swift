// SPDX-License-Identifier: MIT
#if DEBUG || PESTO_TEST_HOOKS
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
}
#endif
