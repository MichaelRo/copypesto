// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore
@testable import PestoMobile

@Suite("iOS GIF, Preview, and NSFW card revision")
@MainActor
struct MobileGIFAndNSFWTests {
    @Test("Strict hides flagged clips while preserving the previous display preference")
    func whenStrictEnabled_thenLegacyDisplayChoiceStaysStored() {
        let defaults = ThrowawayDefaults.make()
        defaults.set(NSFWMode.show.rawValue, for: Setting.nsfwMode)
        defaults.set(true, for: Setting.skipSensitiveMedia)
        #expect(NSFWMode.current(from: defaults) == .hide)
        #expect(defaults.value(for: Setting.nsfwMode) == NSFWMode.show.rawValue)

        defaults.set(false, for: Setting.skipSensitiveMedia)
        #expect(NSFWMode.current(from: defaults) == .show)
    }

    @Test("ClipCard.Revision changes when analysisPending clears and isNSFW flips true")
    func whenPendingImageBecomesNSFW_thenRevisionChanges() {
        let item = ClipboardItem(
            type: .image,
            previewText: "",
            contentHash: "abc",
            byteSize: 1024,
            deviceID: "test-device",
            sequenceNumber: 1
        )
        item.analysisPending = true
        item.isNSFW = false
        let pendingRevision = ClipCard.Revision(item)

        item.analysisPending = false
        item.isNSFW = true
        let nsfwRevision = ClipCard.Revision(item)

        #expect(pendingRevision != nsfwRevision)
    }
}
