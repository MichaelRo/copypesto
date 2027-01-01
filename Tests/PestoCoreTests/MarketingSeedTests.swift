// SPDX-License-Identifier: MIT
#if DEBUG
import Foundation
import ImageIO
import SwiftData
import Testing
@testable import PestoCore

@Suite("Marketing seed")
struct MarketingSeedTests {
    @Test("Store previews show a full collection and several matches alongside the scanned pass")
    func whenPreviewOpens_thenCollectionHasDistinctClips() throws {
        let opening = try #require(MarketingSeed.Opening(rawValue: "storePreview"))
        let entries = MarketingSeed.captures(opening: opening)
        let trip = entries.filter { $0.collectionID == MarketingSeed.collections.first?.id }
        #expect(trip.count == 22)
        #expect(!trip.contains { $0.capture.payloadString == "https://copypesto.net/docs/" })
        #expect(trip.count { $0.capture.payloadString?.contains("Gate") == true } == 4)
        #expect(Set(entries.map(\.id)).count == entries.count)
        #expect(Set(entries.map(\.capture.contentHash)).count == entries.count)
        #expect(entries.last?.capture.payloadString == "Gate B7")
    }

    @Test("both openings contain the same 42 distinct clips, with only the timestamps changed")
    func whenOpeningChanges_thenOnlyOrderChanges() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let web = MarketingSeed.captures(opening: .web, now: now)
        let store = MarketingSeed.captures(opening: .appStore, now: now)
        #expect(web.count == 42)
        #expect(Set(web.map(\.id)).count == 42)
        #expect(Set(web.map(\.capture.contentHash)).count == 42)
        #expect(web.map(\.id) != store.map(\.id))
        #expect(web.sorted { $0.id.uuidString < $1.id.uuidString }.map(\.capture.contentHash)
            == store.sorted { $0.id.uuidString < $1.id.uuidString }.map(\.capture.contentHash))
        #expect(web.last?.capture.payloadString?.contains("Friday at 7:00 pm") == true)
        #expect(store.last?.capture.payloadString == "Gate B7")
        #expect(web.map(\.capture.timestamp) == web.map(\.capture.timestamp).sorted())
    }

    @Test("each App Store scene is in order, and its synced clips are a week old and hold no secret")
    func whenStoreScenesAreBuilt_thenTheyShowOnlyWhatPestoDoes() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        for scene in [MarketingSeed.StoreScene.everyday, .secrets, .synced, .sorting, .booking, .artwork] {
            let entries = scene.entries(now: now)
            #expect(Set(entries.map(\.id)).count == entries.count)
            #expect(entries.map(\.capture.timestamp) == entries.map(\.capture.timestamp).sorted())
        }
        let booking = MarketingSeed.StoreScene.booking.entries(now: now)
        #expect(booking.last?.capture.payloadString?.contains("Train to Genoa") == true)
        let synced = MarketingSeed.StoreScene.synced.entries(now: now)
        #expect(!synced.contains { $0.capture.payloadString?.contains("Dana") == true })
        #expect(!synced.contains { $0.capture.payloadString?.contains("Train to Genoa") == true })
        #expect(!synced.contains { $0.capture.payloadString?.contains("4242") == true })
        #expect(synced.allSatisfy { now.timeIntervalSince($0.capture.timestamp) >= 7 * 86_400 })
    }

    @Test("all seeded clips belong to one of the five styled collections")
    func whenCollectionsAreBuilt_thenEveryClipIsFiled() {
        let clips = MarketingSeed.captures(opening: .web)
        let collections = MarketingSeed.collections
        #expect(collections.map(\.name) == ["Trip", "Dinner", "Work", "Design", "Dev"])
        #expect(Set(collections.map(\.id)).count == 5)
        #expect(Set(collections.map(\.symbol)).count == 5)
        #expect(Set(collections.map(\.colorHex)).count == 5)
        #expect(collections.map { collection in clips.count { $0.collectionID == collection.id } } == [8, 11, 7, 6, 10])
    }

    @Test("every marketing clip has a real source name and a color, with bounded icons where available")
    func whenCatalogIsBuilt_thenItCoversEverySource() throws {
        let catalog = MarketingSeed.sourceApps
        let clips = MarketingSeed.captures(opening: .web)
        #expect(Set(clips.compactMap(\.capture.sourceBundleID)) == Set(catalog.map(\.bundleID)))
        #expect(Set(["Safari", "Notes", "Xcode", "Finder"]).isSubset(of: Set(catalog.map(\.displayName))))
        for app in catalog {
            #expect(!app.bundleID.hasPrefix("net.copypesto.fixture."))
            #expect(SyncAppCatalog.isColorHex(app.dominantColorHex))
            #expect(app.iconData.count <= 5120)
            guard !app.iconData.isEmpty else { continue }
            let source = try #require(CGImageSourceCreateWithData(app.iconData as CFData, nil))
            let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
            #expect(image.width == 48 && image.height == 48)
        }
    }

    @Test("a repeated install keeps the five collections and forty-two encrypted clips with their source colors")
    @MainActor
    func whenInstalledTwice_thenExistingRowsAndSourceLookAreKept() async throws {
        let container = try ModelContainerSetup.makeInMemory()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("marketing-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        let service = StorageService(modelContainer: container, environment: .testing {
            $0.sourceApps = MarketingSeed.SourceResolver()
            $0.linkPreviews = LinkPreviewImageStore(directory: directory)
        })
        let firstCount = try await MarketingSeed.install(opening: .web, container: container, service: service)
        let firstItems = try ModelContext(container).fetch(FetchDescriptor<ClipboardItem>())
        let firstDates = Dictionary(uniqueKeysWithValues: firstItems.map { ($0.id, $0.timestamp) })
        let secondCount = try await MarketingSeed.install(opening: .appStore, container: container, service: service)
        let context = ModelContext(container)
        let items = try context.fetch(FetchDescriptor<ClipboardItem>())
        let boards = try context.fetch(FetchDescriptor<Pinboard>())
        #expect(firstCount == 42 && secondCount == 42)
        #expect(items.count == 42 && boards.count == 5)
        #expect(Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0.timestamp) }) == firstDates)
        let colors = Dictionary(uniqueKeysWithValues: MarketingSeed.sourceApps
            .map { ($0.bundleID, $0.dominantColorHex) })
        for item in items {
            let bundle = try #require(item.sourceBundleID)
            #expect(item.blob?.encryptedData.isEmpty == false)
            #expect(item.sourceDominantColorHex == colors[bundle])
            #expect(item.sourceIconData == nil)
        }
        let newest = items.sorted { $0.timestamp > $1.timestamp }.prefix(12)
        #expect(Set(newest.map(\.type)) == Set(ClipboardType.allCases), "the first cards show every type of clip")
        #expect(newest.contains { $0.sensitivityRaw != nil })
        #expect(items.filter(\.isTemplate).map(\.customTitle) == ["Dinner invite"])
        #expect(items.count(where: { $0.sensitivityRaw != nil }) == 1)
    }

    @Test("the sample photos come from design/sample-clips, so no picture shows a drawing in their place")
    func whenAPictureIsSeeded_thenItIsAPhoto() {
        let pictures = MarketingSeed.captures(opening: .web).filter { $0.capture.payloadString == nil }
        let types = pictures.map(\.capture.typeIdentifier)
        #expect(types.count { $0 == "public.jpeg" } == 4)
        #expect(types.count { $0 == "com.compuserve.gif" } == 1)
    }

    @Test("the boarding pass is found by its printed gate")
    func whenBoardingPassIsRead_thenTheGateIsFound() async throws {
        guard VisionAvailability.canRecognizeText else { return }
        let picture = try #require(MarketingSeed.captures(opening: .appStore).dropLast().last?.capture.payload)
        let text = try #require(await OCRService().recognize(imageData: picture))
        #expect(text.localizedCaseInsensitiveContains("gate b7"))
    }
}
#endif
