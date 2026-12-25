#!/usr/bin/env swift
// SPDX-License-Identifier: MIT
// Puts the contact's name over a test chat's phone number, in place:
// swift scripts/name-chat.swift <capture.png> <light|dark> <name>
// The Simulator's Messages titles its sample conversation with a number, whatever its contact is called.
import AppKit

let arguments = CommandLine.arguments
guard arguments.count == 4, ["light", "dark"].contains(arguments[2]) else {
    fputs("usage: name-chat.swift <capture.png> <light|dark> <name>\n", stderr)
    exit(2)
}

let isDark = arguments[2] == "dark"
let file = URL(fileURLWithPath: arguments[1])
guard let bitmap = (try? Data(contentsOf: file)).flatMap(NSBitmapImageRep.init(data:)), let screen = bitmap.cgImage,
      screen.width == 1320, screen.height == 2868 else
{
    fputs("\(file.path) is not a capture of an iPhone Pro Max (1320 by 2868)\n", stderr)
    exit(1)
}

let size = CGSize(width: screen.width, height: screen.height)
guard let context = CGContext(
    data: nil, width: screen.width, height: screen.height, bitsPerComponent: 8, bytesPerRow: 0,
    space: screen.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!,
    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
) else {
    fputs("cannot make the picture\n", stderr)
    exit(1)
}

/// A place in the capture, counted from its top left corner.
func place(_ x: Double, _ y: Double, _ width: Double, _ height: Double) -> CGRect {
    CGRect(x: x, y: size.height - y - height, width: width, height: height)
}

let photo = place(569, 185, 182, 182)
let pill = place(532, 351, 256, 97)
let ink = isDark ? NSColor.white : NSColor.black
context.draw(screen, in: CGRect(origin: .zero, size: size))
context.setFillColor(CGColor(gray: isDark ? 0 : 1, alpha: 1))
context.fill(place(365, 140, 590, 336))

let shape = CGPath(roundedRect: pill, cornerWidth: pill.height / 2, cornerHeight: pill.height / 2, transform: nil)
context.addPath(shape)
context.setFillColor(CGColor(gray: isDark ? 0.09 : 1, alpha: 1))
context.fillPath()
context.addPath(shape)
context.setStrokeColor(CGColor(gray: isDark ? 1 : 0, alpha: isDark ? 0.14 : 0.08))
context.setLineWidth(1.5)
context.strokePath()

let title = NSMutableAttributedString(string: arguments[3], attributes: [
    .font: NSFont.systemFont(ofSize: 50, weight: .semibold), .foregroundColor: ink, .kern: -0.6
])
title.append(NSAttributedString(string: " ›", attributes: [
    .font: NSFont.systemFont(ofSize: 40, weight: .semibold), .foregroundColor: NSColor(white: 0.56, alpha: 1)
]))
NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
let words = title.size()
title.draw(at: CGPoint(x: pill.midX - words.width / 2, y: pill.midY - words.height / 2))

context.addEllipse(in: photo)
context.clip()
context.draw(screen, in: CGRect(origin: .zero, size: size))

guard let picture = context.makeImage(),
      let png = NSBitmapImageRep(cgImage: picture).representation(using: .png, properties: [:]) else
{
    fputs("cannot write the picture\n", stderr)
    exit(1)
}

try png.write(to: file)
