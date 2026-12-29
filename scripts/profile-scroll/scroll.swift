// SPDX-License-Identifier: MIT
import AppKit
import ApplicationServices

guard AXIsProcessTrusted() else {
    print("NOT_TRUSTED")
    exit(2)
}

let screen = NSScreen.main!.frame
let point = CGPoint(x: screen.width / 2, y: screen.height - 110)
CGWarpMouseCursorPosition(point)
CGAssociateMouseAndMouseCursorPosition(1)
// A warp moves the cursor without an event, so the window server may still route scrolling to the window that was under
// it before. A real mouse-moved event first sends the scroll to the shelf.
if let move = CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: point, mouseButton: .left) {
    move.post(tap: .cghidEventTap)
}

//// Pixel deltas with no gesture phases. Events marked continuous, with the scroll and momentum phases a trackpad
/// sends, were accepted and then ignored by the shelf (it never moved: `profile-scroll.sh` measured 16 points of
/// travel), while the same deltas without the phases scroll it, one 90 Hz step at a time.
func post(dx: Int32) {
    guard let e = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: 0, wheel2: dx, wheel3: 0) else { return }
    e.location = point
    e.post(tap: .cghidEventTap)
}

let args = Array(CommandLine.arguments.dropFirst())
let deep = args.contains("--deep")
let sweeps = args.first(where: { !$0.hasPrefix("--") }).flatMap(Int.init) ?? (deep ? 24 : 6)
Thread.sleep(forTimeInterval: 1.0)
for sweep in 0..<sweeps {
    // On the app's perf-timeline clock, so `scroll_cadence.py --input` can tell a late input from a late frame.
    print("sweep \(sweep) \(clock_gettime_nsec_np(CLOCK_UPTIME_RAW))")
    // Default mode alternates left/right; `--deep` drives half the sweeps continuously forward across hundreds of cards
    // with minimal pause, then races back to test deep cache eviction, thumbnail decoding, and memory growth.
    let direction: Int32 = if deep {
        sweep < sweeps / 2 ? -1 : 1
    } else {
        sweep % 2 == 0 ? -1 : 1
    }
    let peakBoost: Double = deep ? 65 : 30
    let baseSpeed: Double = deep ? 60 : 40
    for step in 0..<90 {
        let speed = Int32(baseSpeed + peakBoost * sin(Double(step) / 90 * .pi))
        post(dx: direction * speed)
        Thread.sleep(forTimeInterval: 1.0 / 90)
    }
    if !deep {
        for step in 0..<30 {
            post(dx: direction * Int32(max(1, 30 - step)))
            Thread.sleep(forTimeInterval: 1.0 / 90)
        }
        Thread.sleep(forTimeInterval: 0.4)
    }
}

print("end \(clock_gettime_nsec_np(CLOCK_UPTIME_RAW))")
print("DONE")
