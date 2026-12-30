// SPDX-License-Identifier: MIT
import AppKit
import ApplicationServices

guard AXIsProcessTrusted() else {
    print("NOT_TRUSTED")
    exit(2)
}

guard let screen = NSScreen.main?.frame else {
    print("NO_MAIN_SCREEN")
    exit(2)
}

let point = CGPoint(x: screen.width / 2, y: screen.height - 110)
CGWarpMouseCursorPosition(point)
CGAssociateMouseAndMouseCursorPosition(1)
// A warp moves the cursor without an event, so the window server may still route scrolling to the window that was under
// it before. A real mouse-moved event first sends the scroll to the shelf.
if let move = CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: point, mouseButton: .left) {
    move.post(tap: .cghidEventTap)
}

/// Native display cadence (prefer `NSScreen.main?.maximumFramesPerSecond` so 60 Hz panels reporting `0` from
/// `CGDisplayMode` aren't bumped to 120 Hz, and clamp to 60...120 Hz so events never beat against ProMotion).
let displayHz: Double = {
    if let fps = NSScreen.main?.maximumFramesPerSecond, fps > 0 {
        return min(max(Double(fps), 60.0), 120.0)
    }
    if let mode = CGDisplayCopyDisplayMode(CGMainDisplayID()), mode.refreshRate > 0 {
        return min(max(mode.refreshRate, 60.0), 120.0)
    }
    return 120.0
}()

let stepNanos = UInt64((1_000_000_000.0 / displayHz).rounded())
let scaleForRate = 90.0 / displayHz

func sleepUntil(_ deadlineNanos: UInt64) {
    let now = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
    guard deadlineNanos > now else { return }
    let remaining = deadlineNanos - now
    var req = timespec(tv_sec: Int(remaining / 1_000_000_000), tv_nsec: Int(remaining % 1_000_000_000))
    nanosleep(&req, nil)
}

/// Pixel deltas with no gesture phases. Events marked continuous, with the scroll and momentum phases a trackpad
/// sends, were accepted and then ignored by the shelf (it never moved: `profile-scroll.sh` measured 16 points of
/// travel), while the same deltas without the phases scroll it at the display's native cadence.
func post(dx: Int32) {
    guard let e = CGEvent(
        scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: 0, wheel2: dx, wheel3: 0
    ) else { return }
    e.location = point
    e.post(tap: .cghidEventTap)
}

let args = Array(CommandLine.arguments.dropFirst())
let knownFlags: Set<String> = ["--deep", "--sustained"]
var deep = false
var sustained = false
var positionalSweeps: Int?
for arg in args {
    if knownFlags.contains(arg) {
        if arg == "--deep" { deep = true }
        if arg == "--sustained" { sustained = true }
    } else if positionalSweeps == nil, let parsed = Int(arg), parsed > 0 {
        positionalSweeps = parsed
    } else {
        fputs("scroll: invalid argument '\(arg)' (expected positive sweep count, --deep, or --sustained)\n", stderr)
        exit(2)
    }
}

let continuous = deep || sustained
let sweeps = positionalSweeps ?? (sustained ? 40 : deep ? 24 : 6)
let sweepSteps = Int(displayHz.rounded())
let decelSteps = Int((displayHz / 3.0).rounded())

Thread.sleep(forTimeInterval: 1.0)
for sweep in 0..<sweeps {
    // On the app's perf-timeline clock, so `scroll_cadence.py --input` can tell a late input from a late frame.
    let sweepStart = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
    print("sweep \(sweep) \(sweepStart)")
    // Default mode alternates left/right; `--deep` drives half forward then races back; `--sustained` drives every
    // sweep continuously forward without reversing to catch smoothness degradation across distance and pagination.
    let direction: Int32 = if sustained {
        -1
    } else if deep {
        sweep < sweeps / 2 ? -1 : 1
    } else {
        sweep % 2 == 0 ? -1 : 1
    }
    let peakBoost: Double = (sustained ? 140 : deep ? 65 : 30) * scaleForRate
    let baseSpeed: Double = (sustained ? 120 : deep ? 60 : 40) * scaleForRate
    var nextDeadline = sweepStart
    for step in 0..<sweepSteps {
        let speed = Int32(max(1, (baseSpeed + peakBoost * sin(Double(step) / Double(sweepSteps) * .pi)).rounded()))
        post(dx: direction * speed)
        nextDeadline &+= stepNanos
        sleepUntil(nextDeadline)
    }
    if !continuous {
        for step in 0..<decelSteps {
            let speed = Int32(max(1, (Double(decelSteps - step) * 30.0 / Double(decelSteps) * scaleForRate).rounded()))
            post(dx: direction * speed)
            nextDeadline &+= stepNanos
            sleepUntil(nextDeadline)
        }
        let pauseStart = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
        Thread.sleep(forTimeInterval: 0.4)
        let pauseEnd = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
        print("pause \(sweep) \(pauseStart) \(pauseEnd)")
    }
}

print("end \(clock_gettime_nsec_np(CLOCK_UPTIME_RAW))")
print("DONE")
