// SPDX-License-Identifier: MIT
import Foundation
import Testing

@Suite("The keyboard's Debug Ask memory probe")
@MainActor
struct KeyboardAskProbeTests {
    @Test("the probe reads a footprint and iOS's headroom, and names both in its report")
    func whenSampled_thenFootprintAndHeadroomAreReported() async {
        #expect(KeyboardAskProbe.footprint() > 0)
        let report = await KeyboardAskProbe.run()
        #expect(report.peakFootprint >= report.before.footprint)
        #expect(report.summary.contains("Footprint"))
        #expect(report.summary.contains("Headroom"))
        #expect(!report.outcome.isEmpty)
    }
}
