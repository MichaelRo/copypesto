// SPDX-License-Identifier: MIT
// Builds the master jar: lid, gap and shouldered body from the app icon's geometry (design/source/icon-layers.swift),
// with
// a lowercase p from Nunito Black cut out of the body as a real font outline.
// Also lays out the wordmark, "pesto" in Nunito Bold, as one path.
// Usage: swift design/source/make-master.swift <Nunito[wght].ttf> [output dir, default design/master]
// Writes pesto-jar.svg (one path, one color, 1024 canvas), pesto-wordmark.svg and pesto-jar-geometry.json (every
// number,
// the p's outline and the wordmark's path as data). brand-art.py and icon-layers.swift read the JSON, so the font is
// needed only to run this script; the font file is never committed (Nunito is SIL OFL 1.1, THIRD-PARTY-NOTICES.md).
import AppKit
import CoreText

struct Lid { let x = 291.0, y = 162.0, width = 442.0, height = 113.0, radius = 56.5 }
struct Body { let x = 205.0, y = 341.0, width = 614.0, height = 520.0, top = 184.0, base = 98.0 }
let lid = Lid()
let body = Body()
let gap = body.y - (lid.y + lid.height)

/// The p is scaled so its tight bounding box is this tall, centred on the body's centre line, top at this y.
let pHeight = 380.0, pCentreX = body.x + body.width / 2, pTop = 416.0

func number(_ v: Double) -> String {
    let s = String(format: "%.2f", v)
    var t = s
    while t.contains(".") && (t.hasSuffix("0") || t.hasSuffix(".")) {
        t.removeLast()
    }
    return t == "-0" ? "0" : t
}

func roundedRect(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ r: Double) -> String {
    "M\(number(x + r)),\(number(y)) H\(number(x + w - r)) A\(number(r)),\(number(r)) 0 0 1 \(number(x + w)),\(number(y + r)) "
        + "V\(number(y + h - r)) A\(number(r)),\(number(r)) 0 0 1 \(number(x + w - r)),\(number(y + h)) "
        + "H\(number(x + r)) A\(number(r)),\(number(r)) 0 0 1 \(number(x)),\(number(y + h - r)) "
        + "V\(number(y + r)) A\(number(r)),\(number(r)) 0 0 1 \(number(x + r)),\(number(y)) Z"
}

func shouldered(_ b: Body) -> String {
    let l = b.x, t = b.y, r = b.x + b.width, d = b.y + b.height
    return "M\(number(l + b.top)),\(number(t)) H\(number(r - b.top)) A\(number(b.top)),\(number(b.top)) 0 0 1 \(number(r)),\(number(t + b.top)) "
        + "V\(number(d - b.base)) A\(number(b.base)),\(number(b.base)) 0 0 1 \(number(r - b.base)),\(number(d)) "
        + "H\(number(l + b.base)) A\(number(b.base)),\(number(b.base)) 0 0 1 \(number(l)),\(number(d - b.base)) "
        + "V\(number(t + b.top)) A\(number(b.top)),\(number(b.top)) 0 0 1 \(number(l + b.top)),\(number(t)) Z"
}

struct Outline {
    var outer: String
    var counter: String
    var box: CGRect
    var fontSize: Double
    var scale: Double
}

/// The glyph's contours in master units (y down). The contour with the larger area is the outer one.
func outline(fontURL: URL, weight: Double, scaleToHeight: Double? = nil, fixedScale: Double? = nil) throws -> Outline {
    guard let descriptors = CTFontManagerCreateFontDescriptorsFromURL(fontURL as CFURL) as? [CTFontDescriptor],
          let base = descriptors.first else
    { throw NSError(
        domain: "master",
        code: 1,
        userInfo: [NSLocalizedDescriptionKey: "no font"]
    ) }
    let wght = NSNumber(value: 0x7767_6874)
    let descriptor = CTFontDescriptorCreateCopyWithVariation(base, wght, CGFloat(weight))
    let font = CTFontCreateWithFontDescriptor(descriptor, 1000, nil)
    var glyph = CTFontGetGlyphWithName(font, "p" as CFString)
    if glyph == 0 {
        var chars: [UniChar] = [0x70]
        CTFontGetGlyphsForCharacters(font, &chars, &glyph, 1)
    }
    guard let raw = CTFontCreatePathForGlyph(font, glyph, nil) else { throw NSError(domain: "master", code: 2) }
    // The variable font draws the stem and the bowl as overlapping contours; even-odd would cut a notch where they
    // cross, so the overlap is resolved into one outline first.
    let path = raw.normalized(using: .winding)
    let tight = path.boundingBoxOfPath
    let k = fixedScale ?? ((scaleToHeight ?? pHeight) / Double(tight.height))
    // font y points up; the master's y points down. Align the bbox top to pTop and its centre to the body centre.
    let tx = pCentreX - k * Double(tight.midX)
    let ty = pTop + k * Double(tight.maxY)
    func map(_ p: CGPoint) -> CGPoint {
        CGPoint(x: tx + k * Double(p.x), y: ty - k * Double(p.y))
    }
    var contours: [[String]] = []
    var areas: [Double] = []
    var cur: [String] = []
    var pts: [CGPoint] = []
    func tag(_ c: String, _ ps: [CGPoint]) -> String {
        c + ps.map { "\(number(Double($0.x))),\(number(Double($0.y)))" }.joined(separator: " ")
    }
    path.applyWithBlock { e in
        let el = e.pointee
        switch el.type {
        case .moveToPoint:
            let p = map(el.points[0])
            cur = [tag("M", [p])]
            pts = [p]
        case .addLineToPoint:
            let p = map(el.points[0])
            cur.append(tag("L", [p]))
            pts.append(p)
        case .addQuadCurveToPoint:
            let c = map(el.points[0]), p = map(el.points[1])
            cur.append(tag("Q", [c, p]))
            pts.append(p)
        case .addCurveToPoint:
            let c1 = map(el.points[0]), c2 = map(el.points[1]), p = map(el.points[2])
            cur.append(tag("C", [c1, c2, p]))
            pts.append(p)
        case .closeSubpath:
            cur.append("Z")
            contours.append(cur)
            var a = 0.0
            for i in 0..<pts.count {
                let p = pts[i], q = pts[(i + 1) % pts.count]
                a += Double(p.x * q.y - q.x * p.y)
            }
            areas.append(abs(a) / 2)
        @unknown default: break
        }
    }
    guard contours.count == 2, let big = areas.indices.max(by: { areas[$0] < areas[$1] }) else {
        throw NSError(
            domain: "master",
            code: 3,
            userInfo: [NSLocalizedDescriptionKey: "expected two contours, got \(contours.count)"]
        )
    }
    let box = CGRect(
        x: tx + k * Double(tight.minX),
        y: ty - k * Double(tight.maxY),
        width: k * Double(tight.width),
        height: k * Double(tight.height)
    )
    return Outline(
        outer: contours[big].joined(),
        counter: contours[1 - big].joined(),
        box: box,
        fontSize: 1000 * k,
        scale: k
    )
}

struct Wordmark {
    var path: String
    var width: Double
    var height: Double
    var xHeight: Double
    var fontSize: Double
}

/// The wordmark: the text set as one line (the font's own kerning), scaled so the ink is `height` tall, with the
/// view box cut to the ink (a descender below, no padding) and y down.
func wordmark(fontURL: URL, text: String, weight: Double, height: Double) throws -> Wordmark {
    guard let descriptors = CTFontManagerCreateFontDescriptorsFromURL(fontURL as CFURL) as? [CTFontDescriptor],
          let base = descriptors.first else { throw NSError(domain: "master", code: 1) }
    let descriptor = CTFontDescriptorCreateCopyWithVariation(base, NSNumber(value: 0x7767_6874), CGFloat(weight))
    let font = CTFontCreateWithFontDescriptor(descriptor, 1000, nil)
    let attributed = NSAttributedString(string: text, attributes: [.font: font])
    let line = CTLineCreateWithAttributedString(attributed)
    var placed: [(path: CGPath, x: Double)] = []
    for run in CTLineGetGlyphRuns(line) as? [CTRun] ?? [] {
        let count = CTRunGetGlyphCount(run)
        var glyphs = [CGGlyph](repeating: 0, count: count)
        var positions = [CGPoint](repeating: .zero, count: count)
        CTRunGetGlyphs(run, CFRangeMake(0, 0), &glyphs)
        CTRunGetPositions(run, CFRangeMake(0, 0), &positions)
        for index in 0..<count {
            if let path = CTFontCreatePathForGlyph(font, glyphs[index], nil) {
                placed.append((path.normalized(using: .winding), Double(positions[index].x)))
            }
        }
    }
    var minX = Double.infinity, maxX = -Double.infinity, minY = Double.infinity, maxY = -Double.infinity
    for item in placed {
        let box = item.path.boundingBoxOfPath
        minX = min(minX, item.x + Double(box.minX))
        maxX = max(maxX, item.x + Double(box.maxX))
        minY = min(minY, Double(box.minY))
        maxY = max(maxY, Double(box.maxY))
    }
    let k = height / (maxY - minY)
    var data = ""
    for item in placed {
        func map(_ p: CGPoint) -> String {
            "\(number(k * (item.x + Double(p.x) - minX))),\(number(k * (maxY - Double(p.y))))"
        }
        item.path.applyWithBlock { element in
            let e = element.pointee
            switch e.type {
            case .moveToPoint: data += "M\(map(e.points[0]))"
            case .addLineToPoint: data += "L\(map(e.points[0]))"
            case .addQuadCurveToPoint: data += "Q\(map(e.points[0])) \(map(e.points[1]))"
            case .addCurveToPoint: data += "C\(map(e.points[0])) \(map(e.points[1])) \(map(e.points[2]))"
            case .closeSubpath: data += "Z"
            @unknown default: break
            }
        }
    }
    return Wordmark(
        path: data,
        width: k * (maxX - minX),
        height: height,
        xHeight: k * Double(CTFontGetXHeight(font)),
        fontSize: 1000 * k
    )
}

func describe(_ o: Outline, weight: Double) -> [String: Any] {
    [
        "font": "Nunito", "file": "Nunito[wght].ttf", "glyph": "p", "weight": weight,
        "fontSize": Double(number(o.fontSize)) ?? 0, "scale": Double(String(format: "%.5f", o.scale)) ?? 0,
        "bbox": [
            "x": Double(number(Double(o.box.minX))) ?? 0,
            "y": Double(number(Double(o.box.minY))) ?? 0,
            "width": Double(number(Double(o.box.width))) ?? 0,
            "height": Double(number(Double(o.box.height))) ?? 0
        ],
        "outerPath": o.outer, "counterPath": o.counter
    ]
}

guard CommandLine.arguments.count == 2 || CommandLine.arguments.count == 3 else {
    FileHandle.standardError
        .write(Data("usage: swift design/source/make-master.swift <Nunito[wght].ttf> [output dir]\n".utf8))
    exit(2)
}

let fontURL = URL(fileURLWithPath: CommandLine.arguments[1])
let folder = URL(
    fileURLWithPath: CommandLine.arguments.count == 3 ? CommandLine.arguments[2] : "design/master",
    isDirectory: true
)
do {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let black = try outline(fontURL: fontURL, weight: 900)
    // The lighter p keeps Black's scale, so the x-height and the bowl do not change; only the strokes thin.
    let bold = try outline(fontURL: fontURL, weight: 700, fixedScale: black.scale)
    let svg = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"1024\" height=\"1024\" viewBox=\"0 0 1024 1024\" role=\"img\" aria-label=\"Pesto jar\">"
        + "<path fill=\"#000\" fill-rule=\"evenodd\" d=\"\(roundedRect(lid.x, lid.y, lid.width, lid.height, lid.radius)) "
        + "\(shouldered(body)) \(black.outer) \(black.counter)\"/></svg>\n"
    try svg.write(to: folder.appendingPathComponent("pesto-jar.svg"), atomically: true, encoding: .utf8)
    let mark = try wordmark(fontURL: fontURL, text: "pesto", weight: 700, height: 32)
    let markSVG = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"\(number(mark.width))\" height=\"\(number(mark.height))\" "
        + "viewBox=\"0 0 \(number(mark.width)) \(number(mark.height))\" role=\"img\" aria-label=\"Pesto\">"
        + "<path fill=\"#000\" fill-rule=\"nonzero\" d=\"\(mark.path)\"/></svg>\n"
    try markSVG.write(to: folder.appendingPathComponent("pesto-wordmark.svg"), atomically: true, encoding: .utf8)
    let geometry: [String: Any] = [
        "canvas": 1024,
        "lid": ["x": lid.x, "y": lid.y, "width": lid.width, "height": lid.height, "radius": lid.radius],
        "gap": gap,
        "body": [
            "x": body.x,
            "y": body.y,
            "width": body.width,
            "height": body.height,
            "shoulderRadius": body.top,
            "baseRadius": body.base
        ],
        "glyphBounds": ["x": body.x, "y": lid.y, "width": body.width, "height": body.y + body.height - lid.y],
        "p": describe(black, weight: 900).merging([
            "targetHeight": pHeight, "centreX": pCentreX, "top": pTop,
            "transform": "master x = centreX + scale * (glyph x - bbox midX), master y = top + scale * (bbox maxY - glyph y); glyph units are the font at size 1000",
            "fill": "evenodd: the outer contour is cleared from the body, the counter is body again"
        ]) { $1 },
        "pBold": describe(bold, weight: 700),
        "wordmark": [
            "text": "pesto", "font": "Nunito", "weight": 700, "fill": "nonzero, one path",
            "width": Double(number(mark.width)) ?? 0, "height": mark.height,
            "xHeight": Double(number(mark.xHeight)) ?? 0,
            "fontSize": Double(number(mark.fontSize)) ?? 0, "path": mark.path
        ] as [String: Any],
        "note": "Units are master pixels on the 1024 canvas, y down. pBold is Nunito Bold, the wordmark's weight, at Black's scale."
    ]
    let data = try JSONSerialization.data(withJSONObject: geometry, options: [.prettyPrinted, .sortedKeys])
    try data.write(to: folder.appendingPathComponent("pesto-jar-geometry.json"))
    print("ok p box \(black.box) size \(number(black.fontSize))")
} catch {
    FileHandle.standardError.write(Data("failed: \(error)\n".utf8))
    exit(1)
}
