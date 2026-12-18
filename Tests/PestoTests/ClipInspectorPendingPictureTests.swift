// SPDX-License-Identifier: MIT
import Foundation
import PestoCore
import Testing
@testable import Pesto

/// The Clip window is a way of showing a clip, so a picture still waiting for its verdict shows no pixels there
/// either (ADR 0003): Show Details… is offered on a pending card.
@Suite("The Clip window waits for a picture's verdict")
@MainActor
struct ClipInspectorPendingPictureTests {
    private func picture(pending: Bool) -> ClipboardItem {
        let item = ClipboardItem(
            type: .image, sourceAppName: "Preview", previewText: "", contentHash: UUID().uuidString,
            byteSize: 10, deviceID: "test-device", sequenceNumber: 1
        )
        item.analysisPending = pending
        return item
    }

    @Test("with the content filter off, a pending picture whose text is read for secrets shows no preview")
    func whenPictureIsPendingAndFilteringIsOff_thenTheWindowShowsNoPreview() {
        #expect(!ClipInspectorView.showsPreview(
            of: picture(pending: true), nsfwMode: .show, secretShown: false, readsPictureText: true
        ))
    }

    @Test("with the content filter on, a pending picture shows no preview")
    func whenPictureIsPendingAndFilteringIsOn_thenTheWindowShowsNoPreview() {
        #expect(!ClipInspectorView.showsPreview(
            of: picture(pending: true), nsfwMode: .blur, secretShown: false, readsPictureText: false
        ))
    }

    @Test("a judged picture shows, and so does a pending one nothing will read or screen")
    func whenPictureIsJudgedOrNothingReadsIt_thenTheWindowShowsIt() {
        #expect(ClipInspectorView.showsPreview(
            of: picture(pending: false), nsfwMode: .blur, secretShown: false, readsPictureText: true
        ))
        #expect(ClipInspectorView.showsPreview(
            of: picture(pending: true), nsfwMode: .show, secretShown: false, readsPictureText: false
        ))
    }

    @Test("revealing an NSFW clip shows its preview in the Clip window while keeping unrevealed clips blurred")
    func whenNSFWClipRevealed_thenInspectorShowsPreview() {
        let item = picture(pending: false)
        item.isNSFW = true
        #expect(!ClipInspectorView.showsPreview(
            of: item, nsfwMode: .blur, nsfwShown: false, secretShown: false, readsPictureText: true
        ))
        #expect(ClipInspectorView.showsPreview(
            of: item, nsfwMode: .blur, nsfwShown: true, secretShown: false, readsPictureText: true
        ))
    }

    @Test("revealing NSFW never bypasses the Touch ID boundary on a secret clip")
    func whenSecretClipHasNSFWShown_thenTouchIDBoundaryStillHidesPreview() {
        let item = picture(pending: false)
        item.isNSFW = true
        item.sensitivityRaw = "api_key"
        #expect(!ClipInspectorView.showsPreview(
            of: item, nsfwMode: .blur, nsfwShown: true, secretShown: false, readsPictureText: true
        ))
        #expect(ClipInspectorView.showsPreview(
            of: item, nsfwMode: .blur, nsfwShown: true, secretShown: true, readsPictureText: true
        ))
    }
}
