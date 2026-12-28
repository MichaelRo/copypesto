#!/usr/bin/env swift
// SPDX-License-Identifier: MIT
// Extracts real 48×48 PNG app icons from the host Mac's installed apps into a local ignored/temp folder
// so iOS/iPadOS marketing captures show real-life Mac app icons without committing Apple artwork to git.
import Foundation
#if canImport(AppKit)
import AppKit

func isSafeLocalDestination(_ url: URL) -> Bool {
    let resolved = url.standardizedFileURL.resolvingSymlinksInPath().path
    let cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).resolvingSymlinksInPath().path
    let temp = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().path
    return resolved.hasPrefix("\(cwd)/.build/")
        || resolved.hasPrefix("/tmp/")
        || resolved.hasPrefix("/private/tmp/")
        || resolved.hasPrefix(temp)
}

func rasterizedPNG(_ image: NSImage, pixels: Int) -> Data? {
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixels,
        pixelsHigh: pixels,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else { return nil }
    rep.size = NSSize(width: pixels, height: pixels)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGraphicsContext.current?.imageInterpolation = .high
    image.draw(
        in: NSRect(x: 0, y: 0, width: pixels, height: pixels),
        from: .zero,
        operation: .copy,
        fraction: 1.0
    )
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

let args = CommandLine.arguments
let outPath = args.count > 1 ? args[1] : ".build/marketing-source-icons"
let outURL = URL(fileURLWithPath: outPath, isDirectory: true)

guard isSafeLocalDestination(outURL) else {
    fputs(
        "export-marketing-app-icons: refusing to write Apple app icons outside .build/ or temp: \(outURL.path)\n",
        stderr
    )
    exit(2)
}

let bundleIDs = [
    "com.apple.Safari",
    "com.apple.Notes",
    "com.apple.MobileSMS",
    "com.apple.ColorSyncUtility",
    "com.apple.dt.Xcode",
    "com.apple.Terminal",
    "com.apple.finder",
    "com.apple.Preview",
    "com.apple.mail"
]
let maxBytes = 8192

do {
    try FileManager.default.createDirectory(at: outURL, withIntermediateDirectories: true)
    var written = 0
    for bundleID in bundleIDs {
        guard let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { continue }
        let icon = NSWorkspace.shared.icon(forFile: appURL.path)
        var png = rasterizedPNG(icon, pixels: 48)
        if let data = png, data.count > maxBytes {
            png = rasterizedPNG(icon, pixels: 32)
        }
        guard let data = png, data.count <= maxBytes else { continue }
        let dest = outURL.appendingPathComponent("\(bundleID).png")
        try data.write(to: dest, options: .atomic)
        written += 1
    }
    print("export-marketing-app-icons: wrote \(written)/\(bundleIDs.count) real icons to \(outURL.path)")
} catch {
    fputs("export-marketing-app-icons: failed: \(error.localizedDescription)\n", stderr)
    exit(1)
}
#else
fputs("export-marketing-app-icons: macOS AppKit required; skipping.\n", stderr)
#endif
