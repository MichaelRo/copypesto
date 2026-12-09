// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoMobile

@Suite("Hang diagnostics log at most one line per interval")
struct HangLogThrottleTests {
    @Test("the first stall is logged, those inside the interval are counted, the next line says how many were skipped")
    func whenStallsBurst_thenOneLinePerIntervalCarriesTheSkippedCount() {
        var throttle = HangLogThrottle(interval: .seconds(5))
        let start = ContinuousClock.now

        #expect(throttle.admit(at: start) == 0)
        #expect(throttle.admit(at: start + .milliseconds(200)) == nil)
        #expect(throttle.admit(at: start + .seconds(4)) == nil)
        #expect(throttle.admit(at: start + .seconds(5)) == 2)
        #expect(throttle.admit(at: start + .seconds(6)) == nil)
        #expect(throttle.admit(at: start + .seconds(11)) == 1)
    }

    @Test("the log file is started again once it passes its cap, never appended to without bound")
    func whenTheFileIsFull_thenItIsReplaced() {
        #expect(HangLogThrottle.appends(toFileOfSize: 0, cap: 1024))
        #expect(HangLogThrottle.appends(toFileOfSize: 1023, cap: 1024))
        #expect(!HangLogThrottle.appends(toFileOfSize: 1024, cap: 1024))
    }
}
