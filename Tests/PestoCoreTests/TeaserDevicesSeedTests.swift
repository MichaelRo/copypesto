// SPDX-License-Identifier: MIT
import Foundation
import ImageIO
import SwiftData
import Testing
@testable import PestoCore

@Suite("Teaser devices seed")
struct TeaserDevicesSeedTests {
    @Test("the Genoa trip clips match the Mac teaser constants and lead the library")
    func whenBuilt_thenGenoaTripClipsLeadInOrder() {
        let entries = TeaserDevicesSeed.captures()
        let newestFirst = Array(entries.reversed())

        #expect(entries.count >= 24)
        #expect(newestFirst[0].capture.payloadString == TeaserDevicesSeed.flightTime)
        #expect(newestFirst[1].capture.payloadString == TeaserDevicesSeed.gateNote)
        #expect(newestFirst[2].capture.payload == ShowcaseArt.boardingPass())
        #expect(newestFirst[3].capture.payloadString == TeaserDevicesSeed.trackingNumber)
        #expect(newestFirst[4].capture.payloadString == TeaserDevicesSeed.cardNumber)
        #expect(newestFirst[5].capture.payloadString == "#C9A227")
        #expect(TeaserDevicesSeed.flightTime == LunchRushSeed.flightTime)
        #expect(TeaserDevicesSeed.trackingNumber == LunchRushSeed.trackingNumber)
        #expect(TeaserDevicesSeed.cardNumber == LunchRushSeed.cardNumber)
        #expect(TeaserDevicesSeed.gateNote == "Gate B7")
    }

    @Test("every address is fictional and no clip holds real tokens or health wording")
    func whenBuilt_thenNoRealDomainsSecretsOrHealthWords() {
        let entries = TeaserDevicesSeed.captures()
        let texts = entries.compactMap(\.capture.payloadString)
            + [TeaserDevicesSeed.snippetTitle, TeaserDevicesSeed.snippetText]
        let banned = ["allerg", "vegan", "gluten", "nut-free", "safe to eat", "healthy", "cure", "diet", "sk-", "ghp_"]

        for text in texts {
            if text.contains("://"), !text.hasPrefix("file://") {
                #expect(
                    text.hasPrefix("https://example.com/") || text.hasPrefix("https://copypesto.net/"),
                    Comment(rawValue: text)
                )
            }
            for word in banned {
                #expect(!text.lowercased().contains(word), Comment(rawValue: "\(word) in \(text)"))
            }
        }
        for entry in entries {
            #expect(entry.capture.frontmostBundleID?.hasPrefix("com.apple.") == true)
        }
    }

    @Test("all seeded clips have distinct deterministic IDs and belong to the five styled collections")
    func whenBuilt_thenIDsAndCollectionsAreDeterministic() {
        let first = TeaserDevicesSeed.captures(now: Date(timeIntervalSince1970: 1_700_000_000))
        let second = TeaserDevicesSeed.captures(now: Date(timeIntervalSince1970: 1_700_000_000))
        let collections = TeaserDevicesSeed.collections
        let collectionIDs = Set(collections.map(\.id))

        #expect(first.map(\.id) == second.map(\.id))
        #expect(Set(first.map(\.id)).count == first.count)
        #expect(collections.map(\.name) == ["Trip", "Dinner", "Work", "Design", "Dev"])
        #expect(first.allSatisfy { collectionIDs.contains($0.collectionID) })
    }

    @Test("every source app used by the seed is in its resolver with a valid hex color")
    func whenCatalogIsBuilt_thenEverySourceIsResolved() {
        let catalog = TeaserDevicesSeed.sourceApps
        let bundleIDs = Set(catalog.map(\.bundleID))
        let entries = TeaserDevicesSeed.captures()

        #expect(Set(entries.compactMap(\.capture.sourceBundleID)).isSubset(of: bundleIDs))
        #expect(Set(["Mail", "Notes", "Safari", "Messages", "Preview", "Xcode"]).isSubset(
            of: Set(catalog.map(\.displayName))
        ))
        for app in catalog {
            #expect(SyncAppCatalog.isColorHex(app.dominantColorHex))
        }
    }

    @Test("installing twice is idempotent and marks synced Genoa clips with the Mac handoff origin")
    @MainActor
    func whenInstalledTwice_thenRowsRemainEncryptedAndHandoffTagged() async throws {
        let container = try ModelContainerSetup.makeInMemory()
        let service = StorageService(modelContainer: container, environment: .testing {
            $0.sourceApps = TeaserDevicesSeed.SourceResolver()
        })

        let firstCount = try await TeaserDevicesSeed.install(
            container: container, service: service, showsHandoff: true
        )
        let secondCount = try await TeaserDevicesSeed.install(
            container: container, service: service, showsHandoff: true
        )
        let context = ModelContext(container)
        let items = try context.fetch(FetchDescriptor<ClipboardItem>())
        let boards = try context.fetch(FetchDescriptor<Pinboard>())

        #expect(firstCount == TeaserDevicesSeed.captures().count)
        #expect(secondCount == firstCount)
        #expect(items.count == firstCount)
        #expect(boards.count == 5)
        for item in items {
            #expect(item.blob?.encryptedData.isEmpty == false)
        }
        let flight = try #require(items.first { $0.id == TeaserDevicesSeed.flightTimeID })
        let gate = try #require(items.first { $0.id == TeaserDevicesSeed.gateID })
        let snippet = try #require(items.first { $0.id == TeaserDevicesSeed.snippetID })
        #expect(flight.syncOrigin == TeaserDevicesSeed.handoffDeviceID)
        #expect(gate.isPinned)
        #expect(gate.syncOrigin == TeaserDevicesSeed.handoffDeviceID)
        #expect(snippet.isPinned)
        #expect(snippet.customTitle == TeaserDevicesSeed.snippetTitle)
    }

    @Test("SeedProfile parses teaserDevices and macCaptures matches entry count")
    func whenProfileParsed_thenTeaserDevicesResolves() {
        let parsed = RuntimeConfiguration.parse(
            arguments: ["-UITestMode"],
            environment: ["PESTO_UITEST_SEED": "teaserDevices"]
        )
        #expect(parsed.seed == .teaserDevices)
        #expect(TeaserDevicesSeed.macCaptures().count == TeaserDevicesSeed.captures().count)
    }

    @Test("boarding pass picture is readable by OCR for Gate")
    func whenBoardingPassSeeded_thenOCRReadsGate() async throws {
        let pass = try #require(TeaserDevicesSeed.captures().first { $0.capture.payload == ShowcaseArt.boardingPass() })
        guard !OCRService.isDisabled(environment: ProcessInfo.processInfo.environment) else { return }

        let text = await OCRService().recognize(imageData: pass.capture.payload)

        #expect(text?.uppercased().contains("GATE") == true)
    }
}
