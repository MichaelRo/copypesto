// SPDX-License-Identifier: MIT
import Foundation
import SwiftData
import Testing
@testable import PestoCore

@Suite("What the keyboard does with a copy made while it is open (ADR 0104)")
struct KeyboardCaptureTests {
    private let text = ["public.utf8-plain-text", "public.html"]
    private let picture = ["com.apple.uikit.image", "public.heic", "public.png", "public.jpeg"]
    private let link = ["public.url", "public.utf8-plain-text"]
    private let remoteMarker = "com.apple.is-remote-clipboard"
    private let xcodeMarker = "com.apple.coredevice.dtpasteboardd.sync"
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func decide(
        _ mode: KeyboardCaptureMode, keepsRemote: Bool = false, types: [String], change: Int = 5, handled: Int = 4
    )
    -> KeyboardCapture.Action {
        KeyboardCapture.decide(
            settings: KeyboardCaptureSettings(mode: mode, keepsRemoteCopies: keepsRemote),
            types: types, changeCount: change, handledChangeCount: handled
        )
    }

    @Test("off never offers or saves anything")
    func whenOff_thenNothing() {
        for types in [text, picture, link, text + [remoteMarker]] {
            #expect(decide(.off, keepsRemote: true, types: types) == .nothing)
        }
    }

    @Test("Automatically saves a new text, picture or link copy; there is no button mode to offer one (ADR 0119)")
    func whenANewSupportedCopyArrives_thenOnlyAutomaticallySaves() {
        for types in [text, picture, link] {
            #expect(decide(.automatic, types: types) == .save, "\(types)")
            #expect(decide(.off, types: types) == .nothing, "\(types)")
        }
        #expect(KeyboardCaptureMode.allCases == [.off, .automatic])
    }

    @Test("a change already handled is handled once, never again")
    func whenTheChangeWasHandled_thenNothing() {
        #expect(decide(.automatic, types: text, change: 7, handled: 7) == .nothing)
    }

    @Test("a copy with any concealed or transient marker is left alone in every mode")
    func whenAMarkerSaysConcealed_thenNothing() {
        for marker in ExclusionRules.concealedTypeMarkers {
            for mode in KeyboardCaptureMode.allCases {
                #expect(decide(mode, keepsRemote: true, types: text + [marker]) == .nothing, "\(marker) \(mode)")
            }
        }
    }

    @Test("the keyboard pastes a PNG, JPEG, or GIF preview with its matching UTType without saving its own write")
    func whenTheKeyboardCopiesAPicture_thenOnlyTheExternalCopyIsSaved() {
        let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x02])
        let jpeg = Data([0xFF, 0xD8, 0xFF])
        let gif = Data("GIF89a\u{01}\u{00}\u{01}\u{00}\u{00}".utf8)
        for (payload, type) in [(png, "public.png"), (jpeg, "public.jpeg"), (gif, "com.compuserve.gif")] {
            let item = KeyboardPicturePaste.item(for: payload)
            #expect(item[type] == payload)
            #expect(decide(.automatic, types: Array(item.keys)) == .nothing)
            #expect(decide(.automatic, types: [type]) == .save)
        }
    }

    @Test("a copy of nothing Pesto keeps is left alone")
    func whenNoTypeIsSupported_thenNothing() {
        #expect(decide(.automatic, types: []) == .nothing)
        #expect(decide(.automatic, types: ["com.apple.notes.richtext", "public.data"]) == .nothing)
    }

    @Test("a copy from another device is kept only when the person keeps those, decided from its types alone")
    func whenTheCopyCameFromAnotherDevice_thenTheSettingDecides() {
        for marker in [remoteMarker, xcodeMarker] {
            #expect(decide(.automatic, keepsRemote: false, types: text + [marker]) == .nothing, "\(marker)")
            #expect(decide(.automatic, keepsRemote: true, types: text + [marker]) == .save, "\(marker)")
        }
        #expect(KeyboardCapture.isFromAnotherDevice(types: text + [xcodeMarker]))
        #expect(!KeyboardCapture.isFromAnotherDevice(types: text))
    }

    @Test("the setting defaults to off, reads the retired Save Button as off, and is backed up (ADR 0119)")
    func whenTheSettingIsRead_thenOnlyKnownModesCount() throws {
        #expect(Setting.keyboardCapture.defaultValue == KeyboardCaptureMode.off.rawValue)
        #expect(KeyboardCaptureMode(stored: "automatic") == .automatic)
        #expect(KeyboardCaptureMode(stored: "off") == .off)
        #expect(KeyboardCaptureMode(stored: "button") == .off)
        #expect(KeyboardCaptureMode(stored: "always") == .off)
        let sealedByAnOlderApp = Data(#"{"mode":"button","keepsRemoteCopies":true}"#.utf8)
        let settings = try JSONDecoder().decode(KeyboardCaptureSettings.self, from: sealedByAnOlderApp)
        #expect(settings == KeyboardCaptureSettings(mode: .off, keepsRemoteCopies: true))
        #expect(Setting.allNames.contains(Setting.keyboardCapture.name))
    }

    @Test("a set written before capture carries it off; a set carries capture through every copy of itself")
    func whenTheSetIsDecodedOrCopied_thenCaptureIsKept() throws {
        let old = QuickInsertSet(createdAt: Date(timeIntervalSince1970: 1_800_000_000), entries: [])
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(old)) as? [String: Any])
        json.removeValue(forKey: "capture")
        let decoded = try JSONDecoder().decode(QuickInsertSet.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(decoded.capture == .off)

        let settings = KeyboardCaptureSettings(mode: .automatic, keepsRemoteCopies: true)
        let set = old.withCapture(settings)
        #expect(try JSONDecoder().decode(QuickInsertSet.self, from: JSONEncoder().encode(set)).capture == settings)
        #expect(set.withExpiresAt(.now).capture == settings)
        #expect(set.attachingAppIcons { _ in nil }.capture == settings)
        #expect(QuickInsertSet.locked().withCapture(settings).capture == settings)
    }

    @Test("the keyboard's capture reaches the set only while the keyboard is on")
    func whenTheKeyboardIsOff_thenTheSetCarriesNoCapture() throws {
        let settings = KeyboardCaptureSettings(mode: .automatic, keepsRemoteCopies: true)
        let on = QuickInsertSelection.Options(returnsAfterInsert: true, keyboardEnabled: true, capture: settings)
        let off = QuickInsertSelection.Options(returnsAfterInsert: true, keyboardEnabled: false, capture: settings)
        let stored = QuickInsertSelection.Options(
            storedCollections: "*", returnsAfterInsert: true, keyboardEnabled: true, capture: settings
        )
        #expect(on.keyboardCapture == settings)
        #expect(stored.keyboardCapture == settings)
        #expect(off.keyboardCapture == .off)

        let context = try ModelContext(ModelContainerSetup.makeInMemory())
        #expect(try QuickInsertSelection.set(in: context, now: now, options: on).capture == settings)
        #expect(try QuickInsertSelection.set(in: context, now: now, options: off).capture == .off)
    }

    @Test("a copy marked as from another device keeps everything else and names no Mac app as its source")
    func whenACaptureIsMarkedRemote_thenOnlyItsOriginChanges() {
        let local = PasteboardCapture.text("from the iPhone", frontmostBundleID: "com.apple.Notes")
            .with(timestamp: now).with(captureMethod: .share)
        let remote = local.with(isRemote: true)
        #expect(remote.isRemote)
        #expect(remote.sourceBundleID == nil)
        #expect(remote.payloadString == local.payloadString)
        #expect(remote.contentHash == local.contentHash)
        #expect(remote.timestamp == now)
        #expect(remote.captureMethod == .share)
        #expect(!remote.with(isRemote: false).isRemote)
        #expect(remote.with(isRemote: false).sourceBundleID == "com.apple.Notes")
    }
}
