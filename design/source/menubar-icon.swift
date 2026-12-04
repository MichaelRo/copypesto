// SPDX-License-Identifier: MIT
// Draws the menu bar's jar (ADR 0101): the master jar (design/master/pesto-jar-geometry.json), hand-hinted for 1x (18
// px)
// and 2x (36 px). `swift design/source/menubar-icon.swift <Assets.xcassets folder> [master geometry json]` writes
// MenuBarIcon.imageset (the standing glyph) and MenuBarIconCapture1...3.imageset (the lid lifted, for the capture
// animation). `menubar-glyphs.swift` then derives the Locked, Hidden and Paused glyphs from the standing one.
// Every number is in pixels of that scale, origin top-left. The lid, gap, body, shoulders and base are drawn on whole
// pixels; the p is the master's own Nunito outline moved by a piecewise-linear "hint" that snaps its stem, bowl,
// counter
// and descender to whole pixels, so its curves stay the font's. 1x replaces the p's counter with a hard square.
import AppKit

// MARK: Master geometry

enum Command { case move(CGPoint), line(CGPoint), quad(CGPoint, CGPoint), cubic(CGPoint, CGPoint, CGPoint), close }

func parse(_ d: String) -> [Command] {
    var out: [Command] = []
    var letter: Character = "M"
    var nums: [Double] = []
    func flush() {
        let n = nums
        func p(_ i: Int) -> CGPoint {
            CGPoint(x: n[i], y: n[i + 1])
        }
        switch letter {
        case "M" where n.count >= 2: out.append(.move(p(0)))
        case "L" where n.count >= 2: out.append(.line(p(0)))
        case "Q" where n.count >= 4: out.append(.quad(p(0), p(2)))
        case "C" where n.count >= 6: out.append(.cubic(p(0), p(2), p(4)))
        case "Z": out.append(.close)
        default: break
        }
        nums = []
    }
    var token = ""
    func endToken() {
        if !token.isEmpty { nums.append(Double(token) ?? 0)
            token = ""
        }
    }
    for ch in d {
        if ch.isLetter {
            endToken()
            flush()
            letter = ch
            if ch == "Z" { flush() }
        } else if ch == "," || ch == " " {
            endToken()
        } else if ch == "-" {
            endToken()
            token = "-"
        } else {
            token.append(ch)
        }
    }
    endToken()
    flush()
    return out
}

func allPoints(_ commands: [Command]) -> [CGPoint] {
    commands.flatMap { c -> [CGPoint] in
        switch c {
        case let .move(p), let .line(p): return [p]
        case let .quad(a, b): return [a, b]
        case let .cubic(a, b, c): return [a, b, c]
        case .close: return []
        }
    }
}

func path(_ commands: [Command], _ map: (CGPoint) -> CGPoint) -> CGPath {
    let p = CGMutablePath()
    for c in commands {
        switch c {
        case let .move(a): p.move(to: map(a))
        case let .line(a): p.addLine(to: map(a))
        case let .quad(a, b): p.addQuadCurve(to: map(b), control: map(a))
        case let .cubic(a, b, c): p.addCurve(to: map(c), control1: map(a), control2: map(b))
        case .close: p.closeSubpath()
        }
    }
    return p
}

struct Letter {
    var outer: [Command]
    var counter: [Command]
    /// Master-unit positions of the p's features: stem left, stem right (counter left), counter right, bowl right.
    var xs: [Double]
    /// Bowl top, counter top, counter bottom, bowl bottom, descender bottom.
    var ys: [Double]
}

func letter(_ node: [String: Any]) -> Letter {
    let outer = parse(node["outerPath"] as? String ?? "")
    let counter = parse(node["counterPath"] as? String ?? "")
    let o = allPoints(outer), c = allPoints(counter)
    let ox0 = o.map(\.x).min() ?? 0, ox1 = o.map(\.x).max() ?? 0
    let oy0 = o.map(\.y).min() ?? 0, oy1 = o.map(\.y).max() ?? 0
    let cx0 = c.map(\.x).min() ?? 0, cx1 = c.map(\.x).max() ?? 0
    let cy0 = c.map(\.y).min() ?? 0, cy1 = c.map(\.y).max() ?? 0
    // the bowl's lowest point: the outer contour right of the stem, so the descender does not count
    let bowlBottom = o.filter { $0.x > cx0 + 20 }.map(\.y).max() ?? 0
    return Letter(outer: outer, counter: counter, xs: [ox0, cx0, cx1, ox1], ys: [oy0, cy0, cy1, bowlBottom, oy1])
}

func hint(_ v: Double, from: [Double], to: [Double]) -> Double {
    var i = 0
    while i < from.count - 2, v > from[i + 1] {
        i += 1
    }
    let t = (v - from[i]) / (from[i + 1] - from[i])
    return to[i] + t * (to[i + 1] - to[i])
}

let args = CommandLine.arguments
guard args.count >= 2 else {
    FileHandle.standardError
        .write(Data("usage: swift menubar-icon.swift <Assets.xcassets folder> [master geometry json]\n".utf8))
    exit(2)
}

let geometryURL = args.count > 2
    ? URL(fileURLWithPath: args[2])
    : URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .appendingPathComponent("../master/pesto-jar-geometry.json")
guard let geometryData = try? Data(contentsOf: geometryURL),
      let geometry = (try? JSONSerialization.jsonObject(with: geometryData)) as? [String: Any],
      let blackNode = geometry["p"] as? [String: Any] else
{
    FileHandle.standardError.write(Data("cannot read the master geometry at \(geometryURL.path)\n".utf8))
    exit(1)
}

let black = letter(blackNode)

// MARK: Shapes on the pixel grid

struct Corners {
    var tl = 0.0, tr = 0.0, br = 0.0, bl = 0.0
    init(_ all: Double) {
        tl = all
        tr = all
        br = all
        bl = all
    }

    init(tl: Double = 0, tr: Double = 0, br: Double = 0, bl: Double = 0) {
        self.tl = tl
        self.tr = tr
        self.br = br
        self.bl = bl
    }
}

func shape(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ c: Corners) -> CGPath {
    let p = CGMutablePath()
    p.move(to: CGPoint(x: x + c.tl, y: y))
    p.addLine(to: CGPoint(x: x + w - c.tr, y: y))
    if c.tr > 0 { p.addArc(
        tangent1End: CGPoint(x: x + w, y: y),
        tangent2End: CGPoint(x: x + w, y: y + c.tr),
        radius: c.tr
    ) }
    p.addLine(to: CGPoint(x: x + w, y: y + h - c.br))
    if c.br > 0 { p.addArc(
        tangent1End: CGPoint(x: x + w, y: y + h),
        tangent2End: CGPoint(x: x + w - c.br, y: y + h),
        radius: c.br
    ) }
    p.addLine(to: CGPoint(x: x + c.bl, y: y + h))
    if c.bl > 0 { p.addArc(
        tangent1End: CGPoint(x: x, y: y + h),
        tangent2End: CGPoint(x: x, y: y + h - c.bl),
        radius: c.bl
    ) }
    p.addLine(to: CGPoint(x: x, y: y + c.tl))
    if c.tl > 0 { p.addArc(tangent1End: CGPoint(x: x, y: y), tangent2End: CGPoint(x: x + c.tl, y: y), radius: c.tl) }
    p.closeSubpath()
    return p
}

struct Drawing {
    var lid: CGPath
    var body: CGPath
    var cuts: [CGPath] // the letter, cleared from the body
    var refills: [CGPath] // the letter's counter, solid again
}

/// The jar's hinted numbers for one variant and scale. `bodyWidth` is even, so the body centres on the 18 pt canvas.
struct Jar {
    var lidWidth: Double, lidHeight: Double, gap: Double, bodyWidth: Double, bodyHeight: Double
    var shoulder: Double, base: Double
    var top: Double // the lid's top row
}

/// The hinted stops of the p, in pixels: x (stem left, stem right, counter right, bowl right), then y (bowl top,
/// counter top, counter bottom, bowl bottom, descender bottom).
struct Hint { var xs: [Double], ys: [Double] }

/// The master's own proportions (body 28 x 24 px, lid 20 x 5, gap 3) and Nunito Black's p: 4 px stem, 3 px bowl strokes
/// (Black's stem to stroke ratio is 1.33 and 4 : 3 is the same), a 5 x 6 px counter.
let jars: [Int: Jar] = [
    2: Jar(lidWidth: 20, lidHeight: 5, gap: 3, bodyWidth: 28, bodyHeight: 24, shoulder: 8.4, base: 4.5, top: 2),
    1: Jar(lidWidth: 10, lidHeight: 2, gap: 2, bodyWidth: 14, bodyHeight: 12, shoulder: 4, base: 2, top: 1)
]
let hints: [Int: Hint] = [
    2: Hint(xs: [11, 15, 20, 25], ys: [14, 17, 23, 26, 31]),
    1: Hint(xs: [6, 8, 10, 12], ys: [7, 9, 11, 13, 15])
]

func drawing(scale: Int) -> Drawing {
    guard let jar = jars[scale], let h = hints[scale] else { fatalError("no \(scale)x drawing") }
    let canvas = 18.0 * Double(scale)
    let lidX = (canvas - jar.lidWidth) / 2, bodyX = (canvas - jar.bodyWidth) / 2
    let bodyY = jar.top + jar.lidHeight + jar.gap
    let lid = shape(lidX, jar.top, jar.lidWidth, jar.lidHeight, Corners(jar.lidHeight / 2))
    let body = shape(
        bodyX,
        bodyY,
        jar.bodyWidth,
        jar.bodyHeight,
        Corners(tl: jar.shoulder, tr: jar.shoulder, br: jar.base, bl: jar.base)
    )
    let p = black
    let move: (CGPoint) -> CGPoint = { pt in
        CGPoint(x: hint(Double(pt.x), from: p.xs, to: h.xs), y: hint(Double(pt.y), from: p.ys, to: h.ys))
    }
    if scale == 1 {
        // 1x is drawn by hand: a 2 px stem has no room for Nunito's round caps and a 2 px round counter antialiases
        // into a
        // grey diamond. The stem is square, the bowl keeps one rounded side (radius 2) and the counter is a hard 2 x 2.
        let r = h.xs[3] - h.xs[2]
        let letter = CGMutablePath()
        letter.move(to: CGPoint(x: h.xs[0], y: h.ys[0]))
        letter.addArc(
            tangent1End: CGPoint(x: h.xs[3], y: h.ys[0]),
            tangent2End: CGPoint(x: h.xs[3], y: h.ys[0] + r),
            radius: r
        )
        letter.addArc(
            tangent1End: CGPoint(x: h.xs[3], y: h.ys[3]),
            tangent2End: CGPoint(x: h.xs[3] - r, y: h.ys[3]),
            radius: r
        )
        letter.addLine(to: CGPoint(x: h.xs[1], y: h.ys[3]))
        letter.addLine(to: CGPoint(x: h.xs[1], y: h.ys[4]))
        letter.addLine(to: CGPoint(x: h.xs[0], y: h.ys[4]))
        letter.closeSubpath()
        let counter = shape(h.xs[1], h.ys[1], h.xs[2] - h.xs[1], h.ys[2] - h.ys[1], Corners(0))
        return Drawing(lid: lid, body: body, cuts: [letter], refills: [counter])
    }
    return Drawing(lid: lid, body: body, cuts: [path(p.outer, move)], refills: [path(p.counter, move)])
}

func render(_ d: Drawing, scale: Int, lidLift: Double) -> Data {
    let px = 18 * scale
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    ), let ns = NSGraphicsContext(bitmapImageRep: rep) else { fatalError("no bitmap") }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = ns
    let ctx = ns.cgContext
    ctx.translateBy(x: 0, y: CGFloat(px))
    ctx.scaleBy(x: 1, y: -1) // top-left origin, one unit per pixel
    ctx.clear(CGRect(x: 0, y: 0, width: px, height: px))
    ctx.setShouldAntialias(true)
    ctx.setFillColor(NSColor.black.cgColor)

    var move = CGAffineTransform(translationX: 0, y: -lidLift)
    ctx.addPath(d.lid.copy(using: &move) ?? d.lid)
    ctx.fillPath()
    // body, minus the letter, plus its counter: one evenodd path so no seam shows where the pieces meet
    let combined = CGMutablePath()
    combined.addPath(d.body)
    for cut in d.cuts {
        combined.addPath(cut)
    }
    for refill in d.refills {
        combined.addPath(refill)
    }
    ctx.addPath(combined)
    ctx.fillPath(using: .evenOdd)
    NSGraphicsContext.restoreGraphicsState()
    guard let png = rep.representation(using: .png, properties: [:]) else { fatalError("no png") }
    return png
}

/// The capture animation's frames: the lid's rise in pixels at 2x, and at 1x (which has only whole points).
let captureFrames: [(index: Int, lift2x: Double, lift1x: Double)] = [(1, 1, 1), (2, 2, 1), (3, 1, 1)]

func contents(_ file1x: String, _ file2x: String) -> Data {
    let json = """
    {
      "images" : [
        { "filename" : "\(file1x)", "idiom" : "mac", "scale" : "1x" },
        { "filename" : "\(file2x)", "idiom" : "mac", "scale" : "2x" }
      ],
      "info" : { "author" : "xcode", "version" : 1 },
      "properties" : { "template-rendering-intent" : "template" }
    }

    """
    return Data(json.utf8)
}

do {
    let catalog = URL(fileURLWithPath: args[1], isDirectory: true)
    // (image set, file stem, lid rise at 2x, lid rise at 1x)
    var sets: [(String, String, Double, Double)] = [("MenuBarIcon", "menubar", 0, 0)]
    for f in captureFrames {
        sets.append((
            "MenuBarIconCapture\(f.index)",
            "MenuBarIconCapture\(f.index)",
            f.lift2x,
            f.lift1x
        ))
    }
    for (setName, stem, lift2x, lift1x) in sets {
        let folder = catalog.appendingPathComponent("\(setName).imageset", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for scale in [1, 2] {
            let png = render(drawing(scale: scale), scale: scale, lidLift: scale == 2 ? lift2x : lift1x)
            try png.write(to: folder.appendingPathComponent("\(stem)@\(scale)x.png"))
        }
        try contents("\(stem)@1x.png", "\(stem)@2x.png").write(to: folder.appendingPathComponent("Contents.json"))
    }
    print("ok")
} catch {
    FileHandle.standardError.write(Data("failed: \(error)\n".utf8))
    exit(1)
}
