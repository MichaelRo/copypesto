// SPDX-License-Identifier: MIT
import Testing
@testable import PestoMobile

@Suite("The collection name in the bar asks for its own width, short of the controls (December 3, note 9)")
struct LibraryTitleRoomTests {
    @Test("the controls begin where the bar draws them on a 402-point iPhone: 290, or 229 with Paste")
    func whenTheControlsShow_thenTheyBeginAtTheMeasuredEdge() {
        #expect(LibraryTitleRoom.controlsMinX(barMaxX: 402, showsPaste: false) == 290)
        #expect(LibraryTitleRoom.controlsMinX(barMaxX: 402, showsPaste: true) == 229)
    }

    @Test("a short name gets its whole width")
    func whenTheNameFits_thenItGetsItsIdealWidth() {
        #expect(LibraryTitleRoom.width(ideal: 37, titleMinX: 72, barMaxX: 402, showsPaste: false) == 37)
        #expect(LibraryTitleRoom.width(ideal: 37, titleMinX: 72, barMaxX: 402, showsPaste: true) == 37)
    }

    @Test("a long name stops the clearance short of the first control, and Paste takes its room")
    func whenTheNameIsLong_thenItStopsShortOfTheControls() {
        #expect(LibraryTitleRoom.width(ideal: 590, titleMinX: 72, barMaxX: 402, showsPaste: false) == 170)
        #expect(LibraryTitleRoom.width(ideal: 590, titleMinX: 72, barMaxX: 402, showsPaste: true) == 109)
        #expect(LibraryTitleRoom.clearance >= 40, "30 points moved the whole bar into its overflow menu")
    }

    @Test("before the bar is measured the name is held to a width that always fits, and never goes negative")
    func whenNothingIsMeasured_thenTheNameIsHeldToTheLimit() {
        #expect(LibraryTitleRoom.width(ideal: 590, titleMinX: nil, barMaxX: 402, showsPaste: true) == 100)
        #expect(LibraryTitleRoom.width(ideal: 40, titleMinX: 72, barMaxX: nil, showsPaste: false) == 40)
        #expect(LibraryTitleRoom.width(ideal: 590, titleMinX: 400, barMaxX: 402, showsPaste: false) == 0)
    }
}
