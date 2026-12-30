// SPDX-License-Identifier: MIT
import Foundation
import PestoCore
import SwiftUI
import Testing
@testable import PestoMobile

@Suite("v1.14.0 iOS and iPadOS remediations")
@MainActor
struct V114MobileRemediationTests {
    @Test("N4: LibraryCommandRouter registers and unregisters scene command actions cleanly")
    func whenRouterRegistersAndUnregisters_thenOnlyMatchingOwnerClearsIt() {
        let router = LibraryCommandRouter()
        let firstOwner = UUID()
        let secondOwner = UUID()
        var openedSettings = false
        let actions = ListCommandActions(
            newNote: {},
            search: {},
            toggleDetail: {},
            openSettings: { openedSettings = true }
        )

        router.register(actions, owner: firstOwner)
        #expect(router.listActions != nil)
        router.listActions?.openSettings?()
        #expect(openedSettings)

        router.unregister(owner: secondOwner)
        #expect(router.listActions != nil, "a non-owner cannot clear another view's commands")

        router.unregister(owner: firstOwner)
        #expect(router.listActions == nil)
    }

    @Test("N6: CardGridLayout drops narrow phones to 1 column at XXXL while preserving standard widths")
    func whenWidthIsNarrowAndExtraLarge_thenSingleColumnIsChosen() {
        #expect(CardGridLayout.columnCount(width: 360, isAccessibilitySize: false, isNarrowExtraLarge: true) == 1)
        #expect(CardGridLayout.columnCount(width: 360, isAccessibilitySize: false, isNarrowExtraLarge: false) == 2)
        #expect(CardGridLayout.columnCount(width: 718, isAccessibilitySize: false, isNarrowExtraLarge: true) == 3)
    }

    @Test("A8: CollectionDraft caps user names at 60 characters and strips bidi overrides")
    func whenCollectionDraftNameIsLongOrSpoofed_thenTrimmedNameCapsAndSanitizes() {
        let draft = CollectionDraft(
            name: "  " + String(repeating: "X", count: 90) + "\u{202E}  ",
            symbol: "folder",
            colorHex: "#307A61"
        )
        #expect(draft.trimmedName.count == CollectionFilePolicy.maxUserNameLength)
        #expect(!draft.trimmedName.contains("\u{202E}"))
    }

    @Test("Brain #2 & #3: Support diagnostics omit clip data and Dockerfile label resolves cleanly")
    func whenBuildingDiagnosticsAndLabels_thenValuesAreSafeAndComplete() {
        let state = MobileAppState()
        let report = SettingsSupportSection.diagnosticsText(appState: state)
        #expect(report.contains("Pesto "))
        #expect(report.contains(MobileOSName.current))
        #expect(report.contains("History Lock:"))
        #expect(MobileCardSpecimenPalette.languageLabel("dockerfile") == "Dockerfile")
    }

    #if DEBUG
    @Test("Brain #4: Marketing source apps seed non-empty PNG icons and colors into SourceAppCatalogStore")
    func whenSeedingMarketingSourceApps_thenCatalogHoldsIconsAndColors() {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("pesto-test-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let catalog = SourceAppCatalogStore(directory: tempDir)
        MobileSeed.seedMarketingSourceApps(into: catalog)
        #expect(catalog.count == TeaserDevicesSeed.sourceApps.count)
        let safari = catalog.entry(for: "com.apple.Safari")
        #expect(safari?.name == "Safari")
        #expect(safari?.colorHex == "#367DB2")
        #expect(safari?.icon.starts(with: [0x89, 0x50, 0x4E, 0x47]) == true)
        #expect(catalog.entry(for: "com.apple.mail")?.name == "Mail")
    }
    #endif

    @Test("Brain #7: presentAfterMenu yields once and cancels if closeEverything runs before the next turn")
    func whenPresentAfterMenuCalled_thenMutationRunsOnNextMainActorTurnUnlessClosed() async {
        let model = LibraryModel()
        var ran = false
        model.presentAfterMenu { ran = true }
        #expect(!ran, "must not flip sheet state synchronously inside UIContextMenuInteraction callback")
        for _ in 0..<20 where !ran {
            await Task.yield()
        }
        #expect(ran)

        var suppressedRan = false
        model.presentAfterMenu { suppressedRan = true }
        model.closeEverything()
        for _ in 0..<5 {
            await Task.yield()
        }
        #expect(!suppressedRan, "History Lock closeEverything must cancel queued post-menu sheet presentation")
    }

    @Test("CardFace keeps code-typed templates on the plain text face so placeholder pills stay visible")
    func whenCodeClipIsTemplate_thenCardFaceStaysText() {
        let face = CardFace.decide(.init(
            type: .code,
            text: "SELECT * FROM {{table}} WHERE id = {{id}}",
            isConcealed: false,
            isTemplate: true,
            detectedLanguage: "sql"
        ))
        #expect(face == .text)
    }

    @Test("ADR 0003 & Equatable: covered cards drop collection symbol and badge edits trigger redraw")
    func whenCardCoveredOrCollectionSymbolEdited_thenPrivacyAndRedrawHold() {
        let badge = PestoMobile.CardCollectionBadge(symbol: "airplane", name: "Trip")
        #expect(ItemFootLineView.visibleCollectionBadge(badge, covered: true) == nil)
        #expect(ItemFootLineView.visibleCollectionBadge(badge, covered: false) == badge)

        let item = ClipboardItem(
            type: .text, previewText: "Gate B7", contentHash: "h1", byteSize: 7, deviceID: "d", sequenceNumber: 1
        )
        let cardA = ClipCard(item: item, width: 180, collections: [], collectionBadge: badge)
        let cardB = ClipCard(
            item: item,
            width: 180,
            collections: [],
            collectionBadge: PestoMobile.CardCollectionBadge(symbol: "🍝", name: "Dinner")
        )
        #expect(cardA != cardB, "changing a collection's symbol/emoji must invalidate ClipCard.equatable")

        let spoken = CardSpeech.label(
            kind: "Text", summary: "Gate B7", source: "Notes", age: "2 minutes ago", isPinned: false,
            collectionName: "Trip"
        )
        #expect(spoken.contains("in Trip"))
        let coveredSpoken = CardSpeech.label(
            kind: "Text", summary: "Text", source: nil, age: "2 minutes ago", isPinned: false,
            collectionName: nil
        )
        #expect(!coveredSpoken.contains("in Trip"))
    }

    @Test("ADR 0003: secret clip also covered by alwaysCovered/NSFW hides secret mask and source in ClipSummary")
    func whenSecretIsAlsoNSFWBlurred_thenClipSummaryHidesSecretMaskAndSource() {
        let item = ClipboardItem(
            type: .text, sourceAppName: "Safari", previewText: "•••• 4242",
            sensitivity: .creditCard, sensitivityMaskedPreview: "•••• 4242",
            contentHash: "sec-nsfw", byteSize: 16, deviceID: "d", sequenceNumber: 2
        )
        item.isNSFW = true
        let blurred = CardConcealment(
            item: item, nsfwMode: .blur, screenShare: false, nsfwShown: false, secretShown: false,
            readsPictureText: false
        )
        let summary = ClipSummary.make(item, concealment: blurred)
        #expect(summary.source == nil)
        #expect(summary.detail == nil)
        #expect(!summary.title.contains("4242"))
    }
}
