// SPDX-License-Identifier: MIT
import Foundation
import SwiftData
import Testing
@testable import PestoCore

/// The keyboard cannot read Pesto's settings, so the set carries the Apple Intelligence switch for Ask (ADR 0022).
@Suite("The quick-insert set tells the keyboard whether Ask may use the model")
@MainActor
struct QuickInsertAskFlagTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test("a set written before the flag decodes as rules only")
    func whenAnOldSetIsDecoded_thenTheModelIsNotUsed() throws {
        let set = QuickInsertSet(createdAt: now, entries: [], asksWithModel: true)
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(set)) as? [String: Any])
        #expect(json["asksWithModel"] as? Bool == true)
        json.removeValue(forKey: "asksWithModel")
        let decoded = try JSONDecoder().decode(QuickInsertSet.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(!decoded.asksWithModel)
    }

    @Test("the flag survives encoding and every copy the app or the keyboard makes of the set")
    func whenTheSetIsCopied_thenTheFlagIsKept() throws {
        let set = QuickInsertSet(createdAt: now, entries: [], asksWithModel: true)
        #expect(try JSONDecoder().decode(QuickInsertSet.self, from: JSONEncoder().encode(set)).asksWithModel)
        #expect(set.withExpiresAt(now).asksWithModel)
        #expect(set.withCapture(KeyboardCaptureSettings(mode: .automatic, keepsRemoteCopies: false)).asksWithModel)
        #expect(set.attachingAppIcons { _ in nil }.asksWithModel)
        let copied = QuickInsertEntry(
            id: UUID(), section: .recent, kind: .text, title: "copied", text: "copied", expandsOnInsert: false,
            date: now
        )
        #expect(set.showing([KeyboardAddition(entry: copied, inboxFile: "a")]).asksWithModel)
    }

    @Test("the set carries the person's switch as the options give it")
    func whenTheSetIsBuilt_thenItCarriesTheSwitch() throws {
        let context = try ModelContext(ModelContainerSetup.makeInMemory())
        let on = QuickInsertSelection.Options(returnsAfterInsert: true, asksWithModel: true)
        let off = QuickInsertSelection.Options(returnsAfterInsert: true, asksWithModel: false)
        let stored = QuickInsertSelection.Options(storedCollections: "*", returnsAfterInsert: true, asksWithModel: true)
        #expect(try QuickInsertSelection.set(in: context, now: now, options: on).asksWithModel)
        #expect(try !QuickInsertSelection.set(in: context, now: now, options: off).asksWithModel)
        #expect(stored.asksWithModel)
        #expect(!QuickInsertSelection.Options().asksWithModel, "the model is used only when the app says so")
    }

    @Test("screen-sharing privacy defaults to off and survives encoding and set transforms")
    func whenHidesWhileCapturedIsSet_thenItRoundTripsAndDefaultsToFalse() throws {
        let set = QuickInsertSet(createdAt: now, entries: [], hidesWhileCaptured: true)
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(set)) as? [String: Any])
        #expect(json["hidesWhileCaptured"] as? Bool == true)
        json.removeValue(forKey: "hidesWhileCaptured")
        let legacy = try JSONDecoder().decode(QuickInsertSet.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(!legacy.hidesWhileCaptured)

        #expect(try JSONDecoder().decode(QuickInsertSet.self, from: JSONEncoder().encode(set)).hidesWhileCaptured)
        #expect(set.withExpiresAt(now).hidesWhileCaptured)
        #expect(set.withCapture(KeyboardCaptureSettings(mode: .automatic, keepsRemoteCopies: false)).hidesWhileCaptured)
        #expect(set.attachingAppIcons { _ in nil }.hidesWhileCaptured)
        let copied = QuickInsertEntry(
            id: UUID(), section: .recent, kind: .text, title: "copied", text: "copied", expandsOnInsert: false,
            date: now
        )
        #expect(set.showing([KeyboardAddition(entry: copied, inboxFile: "a")]).hidesWhileCaptured)
        #expect(set.removing(entryIDs: [UUID()]).hidesWhileCaptured)
        #expect(set.removing(collectionID: UUID()).hidesWhileCaptured)
        #expect(KeyboardMenu(hasFullAccess: true, now: now, loadSet: { set }).hidesWhileCaptured)
        #expect(!KeyboardMenu(hasFullAccess: true, now: now, loadSet: { legacy }).hidesWhileCaptured)
        #expect(!KeyboardMenu(hasFullAccess: false, now: now, loadSet: { set }).hidesWhileCaptured)
        #expect(!KeyboardMenu(hasFullAccess: true, now: now, loadSet: { nil }).hidesWhileCaptured)

        let lockedSet = QuickInsertSet(createdAt: now, entries: [], isLocked: true, hidesWhileCaptured: true)
        #expect(!KeyboardMenu(hasFullAccess: true, now: now, loadSet: { lockedSet }).hidesWhileCaptured)
        let expiredSet = set.withExpiresAt(now.addingTimeInterval(-60))
        #expect(!KeyboardMenu(hasFullAccess: true, now: now, loadSet: { expiredSet }).hidesWhileCaptured)
        #expect(!expiredSet.showing([], at: now).hidesWhileCaptured)

        let context = try ModelContext(ModelContainerSetup.makeInMemory())
        let on = QuickInsertSelection.Options(returnsAfterInsert: true, hidesWhileCaptured: true)
        let off = QuickInsertSelection.Options(returnsAfterInsert: true, hidesWhileCaptured: false)
        let stored = QuickInsertSelection.Options(
            storedCollections: "*", returnsAfterInsert: true, hidesWhileCaptured: true
        )
        #expect(try QuickInsertSelection.set(in: context, now: now, options: on).hidesWhileCaptured)
        #expect(try !QuickInsertSelection.set(in: context, now: now, options: off).hidesWhileCaptured)
        #expect(stored.hidesWhileCaptured)
        #expect(!QuickInsertSelection.Options().hidesWhileCaptured)
    }
}
