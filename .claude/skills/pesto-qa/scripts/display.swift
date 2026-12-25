// SPDX-License-Identifier: MIT
// display <width> <height> : sets the virtual Mac's screen, in points, at the sharpest scale it offers
import CoreGraphics

let size = CommandLine.arguments.dropFirst().compactMap(Int.init)
guard size.count == 2 else { fatalError("display <width> <height>") }

let screen = CGMainDisplayID()
let options = [kCGDisplayShowDuplicateLowResolutionModes: true] as CFDictionary
let modes = CGDisplayCopyAllDisplayModes(screen, options) as? [CGDisplayMode] ?? []
let mode = modes.filter { $0.width == size[0] && $0.height == size[1] }.max { $0.pixelWidth < $1.pixelWidth }
guard let mode else { fatalError("This screen has no such size") }

var change: CGDisplayConfigRef?
CGBeginDisplayConfiguration(&change)
CGConfigureDisplayWithDisplayMode(change, screen, mode, nil)
CGCompleteDisplayConfiguration(change, .permanently)
