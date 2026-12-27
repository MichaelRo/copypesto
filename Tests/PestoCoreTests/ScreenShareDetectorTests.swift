// SPDX-License-Identifier: MIT
import CoreGraphics
import Foundation
import Testing
@testable import PestoCore

@Suite("Screen sharing detection")
struct ScreenShareDetectorTests {
    @Test("a running screen-sharing or recording app counts as sharing", arguments: [
        "us.zoom.xos", "com.apple.ScreenSharing", "com.microsoft.teams2", "com.obsproject.obs-studio",
        "com.apple.FaceTime", "com.loom.desktop", "com.hnc.Discord", "com.webex.meetingmanager"
    ])
    func whenSharingAppRunning_thenSharing(bundleID: String) {
        #expect(ScreenShareDetector.isSharing(runningBundleIDs: ["com.apple.finder", bundleID]))
    }

    @Test("the match ignores letter case")
    func whenBundleIDCaseDiffers_thenStillSharing() {
        #expect(ScreenShareDetector.isSharing(runningBundleIDs: ["com.apple.facetime"]))
        #expect(ScreenShareDetector.isSharing(runningBundleIDs: ["US.ZOOM.XOS"]))
    }

    @Test("ordinary apps do not, and neither does a browser that is merely open")
    func whenOnlyOrdinaryApps_thenNotSharing() {
        #expect(!ScreenShareDetector.isSharing(runningBundleIDs: [
            "com.apple.finder",
            "com.apple.Safari",
            "com.google.Chrome",
            "net.copypesto.pesto"
        ]))
        #expect(!ScreenShareDetector.isSharing(runningBundleIDs: []))
    }

    @MainActor
    @Test("a hidden sharing bar still counts until its browser quits")
    func whenTheBarIsHidden_thenCoveredUntilTheBrowserQuits() {
        let desk = FakeDesk()
        let (detector, events) = desk.detector()

        detector.pollOnce()
        #expect(events.all.isEmpty)
        desk.windows = [.sharingBar(pid: 42)]
        detector.pollOnce()
        detector.pollOnce()
        #expect(events.all == [true])

        desk.windows = []
        detector.pollOnce()
        #expect(events.all == [true], "Chrome lets the person hide the bar while the share goes on")

        desk.browsers = [:]
        detector.pollOnce()
        #expect(events.all == [true, false])
    }

    @MainActor
    @Test("another app that gets the browser's process number does not keep the cover")
    func whenThePIDIsReused_thenUncovered() {
        let desk = FakeDesk()
        let (detector, events) = desk.detector()
        desk.windows = [.sharingBar(pid: 42)]
        detector.pollOnce()

        desk.windows = []
        desk.browsers = [42: "com.apple.TextEdit"]
        detector.pollOnce()

        #expect(events.all == [true, false])
    }

    @MainActor
    @Test("the person can say the share ended, and the next share covers again")
    func whenThePersonEndsTheShare_thenOnlyANewOneCovers() {
        let desk = FakeDesk()
        let (detector, events) = desk.detector()
        desk.windows = [.sharingBar(pid: 42)]
        detector.pollOnce()

        detector.personEndedShare()
        detector.pollOnce()
        #expect(events.all == [true, false], "the bar is still there, and the person has spoken")

        desk.windows = []
        detector.pollOnce()
        #expect(events.all == [true, false])
        desk.windows = [.sharingBar(pid: 42)]
        detector.pollOnce()
        #expect(events.all == [true, false, true])
    }

    @MainActor
    @Test("ending one share does not uncover for another that starts")
    func whenAnotherSignalArrivesAfterEnding_thenCovered() {
        let desk = FakeDesk()
        let (detector, events) = desk.detector()
        desk.running = ["us.zoom.xos"]
        detector.pollOnce()
        detector.personEndedShare()
        #expect(events.all == [true, false])

        desk.isMirrored = true
        detector.pollOnce()
        #expect(events.all == [true, false, true])

        desk.isMirrored = false
        detector.pollOnce()
        #expect(events.all == [true, false, true, false], "Zoom, which the person ended, is still open")

        desk.running = []
        detector.pollOnce()
        desk.running = ["us.zoom.xos"]
        detector.pollOnce()
        #expect(events.all.last == true, "opened again, it covers again")
    }

    @MainActor
    @Test("for an app that is only open, the person's word ends when the shelf closes")
    func whenTheShelfCloses_thenAnOpenAppCoversAgain() {
        let desk = FakeDesk()
        let (detector, events) = desk.detector()
        desk.running = ["com.microsoft.teams2"]
        desk.windows = [.sharingBar(pid: 42)]
        detector.pollOnce()
        detector.personEndedShare()
        detector.pollOnce()
        #expect(events.all == [true, false])

        detector.shelfClosed()
        #expect(events.all == [true, false, true], "the next share in Teams looks the same as no share")

        desk.running = []
        detector.pollOnce()
        #expect(events.all == [true, false, true, false], "the browser's bar has not gone away since")
    }

    @MainActor
    @Test("nor does it last longer than five minutes with the shelf or the floating window left open")
    func whenTheExemptionIsOld_thenAnOpenAppCoversAgain() {
        let desk = FakeDesk()
        let (detector, events) = desk.detector()
        desk.isMirrored = true
        detector.pollOnce()
        detector.personEndedShare()
        desk.now += ShareCover.longestExemption - 1
        detector.pollOnce()
        #expect(events.all == [true, false])

        desk.now += 1
        detector.pollOnce()

        #expect(events.all == [true, false, true])
    }

    @MainActor
    @Test("ending a share after its bar was hidden uncovers, and stays so")
    func whenEndedWhileTheBarIsHidden_thenUncovered() {
        let desk = FakeDesk()
        let (detector, events) = desk.detector()
        desk.windows = [.sharingBar(pid: 42)]
        detector.pollOnce()
        desk.windows = []
        detector.pollOnce()

        detector.personEndedShare()
        detector.pollOnce()
        detector.pollOnce()

        #expect(events.all == [true, false])
    }
}

@MainActor
private final class FakeDesk {
    final class Events {
        var all: [Bool] = []
    }

    var now = Date(timeIntervalSince1970: 1_000_000)
    var isMirrored = false
    var running: Set<String> = []
    var windows: [WindowSnapshot] = []
    var browsers: [Int32: String] = [42: "com.google.Chrome"]

    func detector() -> (ScreenShareDetector, Events) {
        let events = Events()
        let detector = ScreenShareDetector(
            isMirrored: { self.isMirrored }, runningBundleIDs: { self.running },
            windowSnapshots: { self.windows }, bundleIDForPID: { self.browsers[$0] }, now: { self.now }
        )
        detector.onStateChange = { events.all.append($0) }
        return (detector, events)
    }
}

private extension WindowSnapshot {
    static func sharingBar(pid: Int32) -> WindowSnapshot {
        WindowSnapshot(
            ownerPID: pid, layer: Int(CGWindowLevelForKey(.statusWindow)), isOnScreen: true,
            width: 420, height: 44, alpha: 1
        )
    }
}
