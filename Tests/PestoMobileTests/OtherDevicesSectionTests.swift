// SPDX-License-Identifier: MIT
import Testing
@testable import PestoMobile

@Suite("Settings' Other Devices says what the toggle adds, with sync on and off")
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
}
