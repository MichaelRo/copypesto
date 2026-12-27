// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore
@testable import PestoMobile

@Suite("Settings' Other Devices says what the toggle adds, with sync on and off")
@MainActor
struct OtherDevicesSectionTests {
    @Test("sync off: Universal Clipboard is how another device's copy arrives, and off keeps this device's copies only")
    func whenSyncIsOff_thenTheFooterExplainsUniversalClipboard() {
        let footer = OtherDevicesSection.footer(syncEnabled: false)
        #expect(footer.contains("Universal Clipboard"))
        #expect(footer.contains("only what you copy on this device"))
        #expect(!footer.contains("sync"))
    }

    @Test("sync on: synced devices arrive either way as one clip, and the toggle adds the devices sync does not reach")
    func whenSyncIsOn_thenTheFooterSaysWhatTheToggleAdds() {
        let footer = OtherDevicesSection.footer(syncEnabled: true)
        #expect(footer.contains("through sync either way"))
        #expect(footer.contains("one clip"))
        #expect(footer.contains("work Mac"))
        #expect(footer != OtherDevicesSection.footer(syncEnabled: false))
    }

    @Test("sync row shows live status when controller exists, falling back to On/Off when nil")
    func whenSyncStatusPresent_thenRowShowsLiveStatus() {
        let off = OtherDevicesSection.syncRowSummary(status: nil, syncEnabled: false)
        #expect(off.title == "Off")
        #expect(off.tone == nil)

        let onFallback = OtherDevicesSection.syncRowSummary(status: nil, syncEnabled: true)
        #expect(onFallback.title == "On")
        #expect(onFallback.tone == nil)

        let live = MobileSyncStatus(
            folderProblem: nil, isEnabled: true, status: .upToDate(Date()), device: .iPhone
        )
        let summary = OtherDevicesSection.syncRowSummary(status: live, syncEnabled: true)
        #expect(summary.title == live.title)
        #expect(summary.tone == .good)
    }
}
