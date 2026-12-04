// SPDX-License-Identifier: MIT
// Derives the "history locked", "clip contents hidden" and "capturing paused" menu-bar glyphs from each base glyph
// (ADR 0101: the master jar and its Nunito p): the same jar with a round badge in its lower right corner, a clear ring
// around the badge and the symbol cut out of
// the badge. The badge is drawn by hand on the pixel grid of each scale (the 2x badge is a 12 px disc with a 1.5 px
// ring and
// the symbol cut out of it; the 1x badge is the bare symbol on a clear pad) rather than set in an SF Symbol, which
// blurs at this size.
// Usage: swift design/source/menubar-glyphs.swift <Assets.xcassets folder>, after menubar-icon.swift.
// Reads MenuBarIcon.imageset/menubar@1x.png and @2x.png and writes MenuBarIconLocked, MenuBarIconHidden and
// MenuBarIconPaused (image set and Contents.json) at both scales.
import AppKit

let arguments = CommandLine.arguments
guard arguments.count == 2 else { fatalError("usage: menubar-glyphs.swift <Assets.xcassets folder>") }
let catalog = URL(fileURLWithPath: arguments[1], isDirectory: true)

struct BadgeSpec {
    let px: Int
    let center: CGPoint
    let radius: CGFloat
    let ring: CGFloat
}

func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, top: CGFloat = 0, all: CGFloat = 0) -> CGPath {
    let p = CGMutablePath()
    if top > 0 {
        p.move(to: CGPoint(x: x, y: y + h))
        p.addLine(to: CGPoint(x: x, y: y + top))
        p.addArc(tangent1End: CGPoint(x: x, y: y), tangent2End: CGPoint(x: x + top, y: y), radius: top)
        p.addLine(to: CGPoint(x: x + w - top, y: y))
        p.addArc(tangent1End: CGPoint(x: x + w, y: y), tangent2End: CGPoint(x: x + w, y: y + top), radius: top)
        p.addLine(to: CGPoint(x: x + w, y: y + h))
        p.closeSubpath()
    } else {
        p.addRoundedRect(in: CGRect(x: x, y: y, width: w, height: h), cornerWidth: all, cornerHeight: all)
    }
    return p
}

func dot(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> CGPath {
    let p = CGMutablePath()
    p.addEllipse(in: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
    return p
}

/// The symbol, as shapes cleared from the badge disc, then shapes put back (a padlock's open middle).
func symbol(_ name: String, scale: Int) -> (cut: [CGPath], keep: [CGPath]) {
    if scale == 2 {
        // The disc is 12 px, centred on (30, 30): a padlock 8 x 8 px, three 2 px dots, two 2 x 6 px bars.
        switch name {
        case "locked":
            return ([rect(27, 26, 6, 5, top: 3), rect(26, 30, 8, 4, all: 1)], [rect(29, 28, 2, 2, all: 0)])
        case "hidden":
            return ([rect(25, 29, 2, 2, all: 0.6), rect(29, 29, 2, 2, all: 0.6), rect(33, 29, 2, 2, all: 0.6)], [])
        default:
            return ([rect(27, 27, 2, 6, all: 0.5), rect(31, 27, 2, 6, all: 0.5)], [])
        }
    }
    // 1x: no disc. The symbol itself is the badge, solid, in the canvas's lower right corner, 5 x 5 px, on a clear pad.
    switch name {
    case "locked":
        return ([], [rect(14, 13, 3, 1), rect(14, 14, 1, 1), rect(16, 14, 1, 1), rect(13, 15, 5, 3)])
    case "hidden":
        return ([], [rect(13, 15, 1, 1), rect(15, 15, 1, 1), rect(17, 15, 1, 1)])
    default:
        return ([], [rect(14, 13, 1, 5), rect(16, 13, 1, 5)])
    }
}

func render(base: CGImage, name: String, scale: Int) -> Data {
    let px = 18 * scale
    let spec = scale == 2
        ? BadgeSpec(px: px, center: CGPoint(x: 30, y: 30), radius: 6, ring: 1.5)
        : BadgeSpec(px: px, center: CGPoint(x: 15.5, y: 15.5), radius: 2.5, ring: 1)
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    )!
    NSGraphicsContext.saveGraphicsState()
    let ns = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = ns
    let ctx = ns.cgContext
    ctx.clear(CGRect(x: 0, y: 0, width: px, height: px))
    ctx.draw(base, in: CGRect(x: 0, y: 0, width: px, height: px))
    ctx.translateBy(x: 0, y: CGFloat(px))
    ctx.scaleBy(x: 1, y: -1) // top-left origin, one unit per pixel
    ctx.setFillColor(NSColor.black.cgColor)

    // 2x: an antialiased disc with the symbol cut out of it. 1x: the symbol stands alone, solid, on a clear pad
    // with its top left corner cut and one pixel of ring built in (a 5 px disc leaves no room to cut a symbol from).
    ctx.setBlendMode(.clear)
    if scale == 2 {
        ctx.addPath(dot(spec.center.x, spec.center.y, spec.radius + spec.ring))
    } else {
        // a 6 x 6 clear pad around the symbol, its top left pixel left alone so the bowl of the p keeps a wall
        for r in [CGRect(x: 13, y: 12, width: 5, height: 6), CGRect(x: 12, y: 13, width: 6, height: 5)] {
            ctx.addRect(r)
        }
    }
    ctx.fillPath()
    ctx.setBlendMode(.normal)
    if scale == 2 {
        ctx.addPath(dot(spec.center.x, spec.center.y, spec.radius))
        ctx.fillPath()
    }
    let shapes = symbol(name, scale: scale)
    ctx.setBlendMode(.clear)
    for path in shapes.cut {
        ctx.addPath(path)
    }
    ctx.fillPath()
    ctx.setBlendMode(.normal)
    for path in shapes.keep {
        ctx.addPath(path)
    }
    ctx.fillPath()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

do {
    for scale in [1, 2] {
        let url = catalog.appendingPathComponent("MenuBarIcon.imageset/menubar@\(scale)x.png")
        guard let image = NSImage(contentsOf: url)?.cgImage(forProposedRect: nil, context: nil, hints: nil),
              image.width == 18 * scale else { fatalError("no \(scale)x base glyph at \(url.path)") }
        for (name, setName) in [
            ("locked", "MenuBarIconLocked"),
            ("hidden", "MenuBarIconHidden"),
            ("paused", "MenuBarIconPaused")
        ] {
            let folder = catalog.appendingPathComponent("\(setName).imageset", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try render(base: image, name: name, scale: scale)
                .write(to: folder.appendingPathComponent("\(setName)@\(scale)x.png"))
            let json = """
            {
              "images" : [
                { "filename" : "\(setName)@1x.png", "idiom" : "mac", "scale" : "1x" },
                { "filename" : "\(setName)@2x.png", "idiom" : "mac", "scale" : "2x" }
              ],
              "info" : { "author" : "xcode", "version" : 1 },
              "properties" : { "template-rendering-intent" : "template" }
            }

            """
            try Data(json.utf8).write(to: folder.appendingPathComponent("Contents.json"))
        }
    }
    print("ok")
} catch {
    FileHandle.standardError.write(Data("failed: \(error)\n".utf8))
    exit(1)
}
