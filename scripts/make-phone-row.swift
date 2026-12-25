#!/usr/bin/env swift
// SPDX-License-Identifier: MIT
// Puts iPhone captures side by side on a clear ground, with the screen's round corners, for the README and the guide:
// swift scripts/make-phone-row.swift <out.png> <light|dark> <capture.png>...
import AppKit

let arguments = CommandLine.arguments
guard arguments.count > 3, ["light", "dark"].contains(arguments[2]) else {
    fputs("usage: make-phone-row.swift <out.png> <light|dark> <capture.png>...\n", stderr)
    exit(2)
}

let screens = arguments.dropFirst(3).map { path -> CGImage in
    guard let data = NSImage(contentsOfFile: path),
          let image = data.cgImage(forProposedRect: nil, context: nil, hints: nil) else
    {
        fputs("cannot read \(path)\n", stderr)
        exit(1)
    }
    return image
}

let width = 1760.0
let gap = 60.0
let edge = 4.0
let each = (width - gap * Double(screens.count - 1) - edge * 2) / Double(screens.count)
let tallest = screens.map { each * Double($0.height) / Double($0.width) }.max() ?? 0
let height = (tallest + edge * 2).rounded(.up)
guard let context = CGContext(
    data: nil, width: Int(width), height: Int(height), bitsPerComponent: 8, bytesPerRow: 0,
    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
) else {
    fputs("cannot make the picture\n", stderr)
    exit(1)
}

context.interpolationQuality = .high
let line = arguments[2] == "dark" ? CGColor(gray: 1, alpha: 0.28) : CGColor(gray: 0, alpha: 0.22)
for (index, screen) in screens.enumerated() {
    let high = each * Double(screen.height) / Double(screen.width)
    let frame = CGRect(x: edge + Double(index) * (each + gap), y: height - edge - high, width: each, height: high)
    let shape = CGPath(roundedRect: frame, cornerWidth: each * 0.125, cornerHeight: each * 0.125, transform: nil)
    context.saveGState()
    context.addPath(shape)
    context.clip()
    context.draw(screen, in: frame)
    context.restoreGState()
    context.addPath(shape)
    context.setStrokeColor(line)
    context.setLineWidth(3)
    context.strokePath()
}

guard let picture = context.makeImage(),
      let png = NSBitmapImageRep(cgImage: picture).representation(using: .png, properties: [:]) else
{
    fputs("cannot write the picture\n", stderr)
    exit(1)
}

try png.write(to: URL(fileURLWithPath: arguments[1]))
