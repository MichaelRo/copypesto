// SPDX-License-Identifier: MIT
import Foundation
import SwiftData
import Testing
@testable import PestoCore

@Suite("A person's own sensitivity rules: a mark covers in every mode, and an app can be covered (ADR 0003)")
@MainActor
struct OwnSensitivityRulesTests {
    private func capture(_ text: String, app: String? = nil) -> PasteboardCapture {
        let payload = Data(text.utf8)
        return PasteboardCapture(
            typeIdentifier: "public.utf8-plain-text", payload: payload, payloadString: text,
            frontmostBundleID: app, contentHash: payload.sha256Hex
        )
    }

    private func make(
        mode: NSFWMode = .blur, strict: Bool = false, learns: Bool = true
    ) throws
    -> (StorageService, ModelContainer) {
        let container = try ModelContainerSetup.makeInMemory()
        let rules = LearnedRuleStore(
            fileURL: FileManager.default.temporaryDirectory
                .appendingPathComponent("own-rules-\(UUID().uuidString)").appendingPathComponent("rules.sealed"),
            isEnabled: { learns }
        )
        let service = StorageService(modelContainer: container, environment: .testing {
            $0.nsfwMode = { mode }
            $0.skipExplicitLinks = { strict }
            $0.learnedRules = rules
        })
        return (service, container)
    }

    private func clips(_ container: ModelContainer) throws -> [ClipboardItem] {
        try ModelContext(container).fetch(FetchDescriptor<ClipboardItem>())
    }

    private func editor(_ context: ModelContext, _ service: StorageService) -> ClipEditor {
        ClipEditor(
            context: context, historyStore: nil, report: { _, body in try? body() }, didEdit: {},
            undoHistory: service.undoHistory, learnedRules: service.learnedRules,
            isLocked: { false }
        )
    }

    // MARK: A person's mark

    @Test("a text the person marks sensitive is covered in every content-filter mode, Show included")
    func whenPersonMarksSensitive_thenClipIsCoveredInEveryFilterMode() async throws {
        let (service, container) = try make()
        try await service.ingest(capture("my sister's address is 12 Elm Road"))
        let context = ModelContext(container)
        let item = try #require(context.fetch(FetchDescriptor<ClipboardItem>()).first)
        #expect(NSFWMode.allCases.allSatisfy { !item.isCoveredByContentFilter(in: $0) })

        editor(context, service).toggleSensitive(item, in: .show)

        for mode in NSFWMode.allCases {
            #expect(item.isCoveredByContentFilter(in: mode), "covered in \(mode)")
        }
        #expect(!ShortcutClipSearch.isOffered(item, nsfwMode: .show, locked: []))
    }

    @Test("a clip the filter flagged stays uncovered in Show until the person marks it, and unmarking lifts both")
    func whenFilterFlaggedClipIsMarkedInShow_thenItCoversAndUnmarkingLifts() async throws {
        let (service, container) = try make(mode: .show)
        try await service.ingest(capture("https://news.example/today"))
        let context = ModelContext(container)
        let item = try #require(context.fetch(FetchDescriptor<ClipboardItem>()).first)
        item.isNSFW = true
        #expect(!item.isCoveredByContentFilter(in: .show))
        let editor = editor(context, service)

        editor.toggleSensitive(item, in: .show)
        #expect(item.isCoveredByContentFilter(in: .show))
        editor.toggleSensitive(item, in: .show)

        #expect(!item.isNSFW)
        #expect(item.metadata.alwaysCovered == nil)
    }

    @Test("undoing a mark lifts the cover in every mode")
    func whenMarkIsUndone_thenCoverIsLifted() async throws {
        let (service, container) = try make()
        try await service.ingest(capture("my sister's address is 12 Elm Road"))
        let context = ModelContext(container)
        let item = try #require(context.fetch(FetchDescriptor<ClipboardItem>()).first)
        editor(context, service).toggleSensitive(item, in: .show)

        _ = try await service.undo()

        let fresh = try #require(clips(container).first)
        #expect(!fresh.isNSFW)
        #expect(fresh.metadata.alwaysCovered == nil)
    }

    @Test("a person's mark is kept when the text is edited")
    func whenMarkedClipIsEdited_thenItStaysCovered() async throws {
        let (service, container) = try make()
        try await service.ingest(capture("first draft of the letter"))
        let context = ModelContext(container)
        let item = try #require(context.fetch(FetchDescriptor<ClipboardItem>()).first)
        editor(context, service).toggleSensitive(item, in: .show)

        _ = try await service.updateText(id: item.id, text: "second draft of the letter")

        let fresh = try #require(clips(container).first)
        #expect(fresh.isCoveredByContentFilter(in: .show))
    }

    // MARK: Cover an app

    @Test("a copy from an app the person asked to cover arrives covered as Sensitive, in every mode")
    func whenCoverAppRuleExists_thenNewCopyFromThatAppArrivesSensitive() async throws {
        let (service, container) = try make(mode: .show)
        service.learnedRules.coverApp(bundleID: "com.example.chat", name: "Chat")

        try await service.ingest(capture("see you at 7", app: "com.example.chat"))
        try await service.ingest(capture("a note from somewhere else", app: "com.example.notes"))

        let byText = try Dictionary(uniqueKeysWithValues: clips(container).map { ($0.blob?.decryptedText() ?? "", $0) })
        let covered = try #require(byText["see you at 7"])
        #expect(covered.isNSFW)
        #expect(covered.sensitivityRaw == nil, "the Sensitive tier is a blur, never the secret mask")
        for mode in NSFWMode.allCases {
            #expect(covered.isCoveredByContentFilter(in: mode))
        }
        #expect(byText["a note from somewhere else"]?.isNSFW == false)
    }

    @Test("a cover-app rule never drops a copy, under Strict or Hide")
    func whenCoverAppRuleExists_thenCopyIsNeverDropped() async throws {
        for (mode, strict) in [(NSFWMode.hide, false), (.blur, true), (.hide, true)] {
            let (service, container) = try make(mode: mode, strict: strict)
            service.learnedRules.coverApp(bundleID: "com.example.chat", name: "Chat")

            try await service.ingest(capture("see you at 7", app: "com.example.chat"))
            try await service.ingest(capture("https://example.org/page", app: "com.example.chat"))

            #expect(try clips(container).count == 2, "mode \(mode), strict \(strict)")
        }
    }

    @Test("a cover-app rule does nothing while learning is off, and teaches nothing")
    func whenLearningIsOff_thenAppRuleIsNeitherTaughtNorApplied() async throws {
        let (service, container) = try make(learns: false)

        #expect(service.learnedRules.coverApp(bundleID: "com.example.chat", name: "Chat") == nil)
        try await service.ingest(capture("see you at 7", app: "com.example.chat"))

        #expect(try clips(container).first?.isNSFW == false)
        #expect(service.learnedRules.all().isEmpty)
    }

    @Test("Always Cover Clips from an App covers this clip and teaches the app, as one Undo step")
    func whenAlwaysCoverIsChosen_thenClipAndRuleGoTogether() async throws {
        let (service, container) = try make()
        try await service.ingest(capture("see you at 7", app: "com.example.chat"))
        let context = ModelContext(container)
        let item = try #require(context.fetch(FetchDescriptor<ClipboardItem>()).first)
        #expect(service.learnedRules.coverAppOffer(
            bundleID: item.sourceBundleID, appName: item.sourceAppName, isRemote: false
        ) != nil)

        editor(context, service).alwaysCoverClips(fromAppOf: item)

        #expect(item.isCoveredByContentFilter(in: .show))
        #expect(service.learnedRules.all().contains(.coverApp, "com.example.chat"))
        #expect(service.learnedRules.coverAppOffer(
            bundleID: "com.example.chat", appName: nil, isRemote: false
        ) == nil, "offered once")
        _ = try await service.undo()
        #expect(service.learnedRules.all().isEmpty)
        #expect(try clips(container).first?.isNSFW == false)
    }

    @Test("the command is not offered without a known app, for another device's copy, or with learning off")
    func whenNoUsableApp_thenNoOffer() throws {
        let (service, _) = try make()
        #expect(service.learnedRules.coverAppOffer(bundleID: nil, appName: "X", isRemote: false) == nil)
        #expect(service.learnedRules.coverAppOffer(bundleID: "com.x", appName: "X", isRemote: true) == nil)
        #expect(service.learnedRules.coverAppOffer(bundleID: "com.x", appName: "X", isRemote: false) == "X")
        let (off, _) = try make(learns: false)
        #expect(off.learnedRules.coverAppOffer(bundleID: "com.x", appName: "X", isRemote: false) == nil)
    }

    @Test("a site or an app added by hand is the only other way a cover rule is taught, and a bad site is refused")
    func whenAddedByHand_thenRulesAreStored() throws {
        let (service, _) = try make()
        let rules = service.learnedRules

        #expect(rules.coverSite("https://News.Example/today"))
        #expect(!rules.coverSite("not a site"))
        #expect(!rules.coverSite("localhost"))
        rules.coverApp(bundleID: " com.example.chat ", name: nil)

        #expect(rules.all().contains(.coverHost, "news.example"))
        #expect(rules.all().contains(.coverApp, "com.example.chat"))
        #expect(LearnedRuleRow.rows(of: rules.all()).contains { $0.isAboutApp && $0.subject == "com.example.chat" })
    }

    @Test("a site typed as a bare host is keyed like a link's host, so www. and a trailing dot still match")
    func whenABareHostIsTypedWithWWW_thenLinksFromThatSiteAreCovered() throws {
        #expect(LearnedSensitivityJudge.siteKey(from: "www.News.Example.") == "news.example")
        #expect(LearnedSensitivityJudge.siteKey(from: "news.example/today") == "news.example")
        #expect(LearnedSensitivityJudge.siteKey(from: "localhost") == nil)
        #expect(LearnedSensitivityJudge.siteKey(from: "news.example:8080") == "news.example")
        #expect(LearnedSensitivityJudge.siteKey(from: "https://www.news.example/today") == "news.example")

        let (service, _) = try make()
        #expect(service.learnedRules.coverSite("www.news.example"))
        #expect(LearnedSensitivityJudge.isExplicitLink(
            "https://news.example/story", rules: service.learnedRules.all()
        ))
        #expect(LearnedSensitivityJudge.isExplicitLink(
            "https://www.news.example/story", rules: service.learnedRules.all()
        ))
    }

    // MARK: Sync

    private func markOnReceiver(_ world: SyncWorld, _ b: SyncWorld.Mac) throws {
        let context = ModelContext(b.container)
        let onB = try #require(context.fetch(FetchDescriptor<ClipboardItem>()).first)
        let editor = ClipEditor(
            context: context, historyStore: nil, report: { _, body in try? body() }, didEdit: {},
            undoHistory: b.service.undoHistory, learnedRules: b.service.learnedRules,
            isLocked: { false }
        )
        world.tick()
        editor.toggleSensitive(onB, in: .show)
    }

    @Test("a sync record never uncovers a clip the person covered on this device")
    func whenSyncRecordSaysNotSensitive_thenReceiverNeverUnhides() async throws {
        let world = try SyncWorld()
        let (a, b) = (world.macs[0], world.macs[1])
        try await world.copy("hello", on: a)
        try await world.apply(world.publish(from: a), on: b)
        try markOnReceiver(world, b)

        try world.setTitle("Greeting", of: "hello", on: a)
        try await world.apply(world.publish(from: a), on: b)

        let fresh = try #require(try world.clip("hello", on: b))
        #expect(fresh.customTitle == "Greeting")
        #expect(fresh.isCoveredByContentFilter(in: .show), "the record said not sensitive; the person's mark stands")
    }

    @Test("a person's mark may cover the clip on another device, but is never carried as the person's own")
    func whenSyncRecordCarriesPersonMark_thenOtherDeviceKeepsItLocalOnly() async throws {
        let world = try SyncWorld()
        let (a, b) = (world.macs[0], world.macs[1])
        try await world.copy("hello", on: a)
        try await world.apply(world.publish(from: a), on: b)
        try markOnReceiver(world, b)

        try await world.apply(world.publish(from: b), on: a)

        let onA = try #require(try world.clip("hello", on: a))
        #expect(onA.isNSFW, "a mark may cover on the other device")
        #expect(onA.metadata.alwaysCovered == nil, "the person's own mark is this device's, never carried")
    }
}
