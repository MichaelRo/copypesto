// SPDX-License-Identifier: MIT
import Foundation
import Testing
import UIKit
@testable import PestoCore
@testable import PestoMobile

@Suite("Card metadata, animated link GIFs, and new color schemas on iOS")
@MainActor
struct CardMetadataParityTests {
    @Test("whole-string color parsing renders bare hex and CSS Color 4 swatches on iOS")
    func whenWholeColorSchema_thenSummaryAndFactsShowColor() {
        let copied = Date(timeIntervalSince1970: 1_800_000_000)
        for text in ["FF8800", "oklch(0.62 0.19 250)", "cmyk(0%, 100%, 100%, 0%)"] {
            let item = ClipboardItem(
                timestamp: copied, type: .color, previewText: text,
                contentHash: text, byteSize: text.utf8.count, deviceID: "d", sequenceNumber: 1
            )
            let summary = ClipSummary.make(
                item,
                concealment: CardConcealment(screenShareBlur: false, sensitiveBlur: false)
            )
            guard case .swatch = summary.visual else {
                Issue.record("Expected swatch for \(text), got \(summary.visual)")
                return
            }
            let facts = ClipFacts.facts(for: item, collectionName: nil, isShown: true)
            #expect(facts.contains { if case .rgb = $0 { return true }
                return false
            })
        }
    }

    private func notesRecord() -> SourceAppRecord {
        let icon = UIGraphicsImageRenderer(size: CGSize(width: 12, height: 12)).pngData { context in
            UIColor.systemYellow.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 12, height: 12))
        }
        return SourceAppRecord(
            bundleID: "com.apple.Notes", displayName: "Notes", iconData: icon, dominantColorHex: "#A57832"
        )
    }

    @Test("a late source catalog identifies a synced clip and supplies its icon and color")
    func whenCatalogArrives_thenAppNameAndLookTakePriorityOverThePeer() {
        let app = notesRecord()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let catalog = SourceAppCatalogStore(directory: directory)
        let clip = ClipboardItem(
            type: .text, sourceBundleID: app.bundleID, sourceAppName: SourceAppRecord.unknownDisplayName,
            sourceDominantColorHex: "#888888", previewText: "Gate B7", contentHash: "gate",
            byteSize: 7, deviceID: "mac", sequenceNumber: 1
        )
        clip.syncOrigin = "mac"
        let device = ["mac": "Work Mac"]
        #expect(PestoMobile.CardFootLine.origin(of: clip, peerDeviceNames: device, sourceApp: nil).appName == nil)

        catalog.merge([.init(
            bundleID: app.bundleID,
            name: app.displayName,
            colorHex: app.dominantColorHex,
            icon: app.iconData
        )])
        let entry = catalog.entry(for: clip.sourceAppLook.bundleID)
        #expect(PestoMobile.CardFootLine.origin(of: clip, peerDeviceNames: device, sourceApp: entry).appName == "Notes")
        #expect(entry.flatMap(ItemFootLineView.icon) != nil)
        let glow = ClipCard.glow(for: clip, apps: catalog, isDark: false, increaseContrast: false, isSelected: false)
        #expect(glow == CardGlow.decide(
            colorHex: app.dominantColorHex,
            isDark: false,
            isGlass: false,
            increaseContrast: false,
            isSelected: false
        ))
        let facts = ClipFacts.factStrings(
            for: clip,
            collectionName: nil,
            isShown: true,
            peerDeviceNames: device,
            sourceApp: entry
        )
        #expect(Array(facts.prefix(2)) == ["Notes", "Synced from Work Mac"])

        let covered = ClipSummary.make(
            clip, concealment: CardConcealment(screenShareBlur: false, sensitiveBlur: true),
            peerDeviceNames: device, sourceApp: entry
        )
        #expect(covered.source == nil)
        let hiddenFacts = ClipFacts.factStrings(
            for: clip, collectionName: nil, isShown: false, peerDeviceNames: device, sourceApp: entry
        )
        #expect(!hiddenFacts.contains("Notes"))
        #expect(!hiddenFacts.contains("Synced from Work Mac"))

        clip.isRemote = true
        #expect(PestoMobile.CardFootLine.origin(of: clip, peerDeviceNames: device, sourceApp: entry).appName == nil)
        #expect(ClipSummary.make(
            clip, concealment: CardConcealment(screenShareBlur: false, sensitiveBlur: false),
            peerDeviceNames: device, sourceApp: entry
        ).source == "Another device")
        #expect(ClipCard.glow(
            for: clip,
            apps: catalog,
            isDark: false,
            increaseContrast: false,
            isSelected: false
        ) == nil)
    }

    @Test("detail facts surface sourceAppName or peer device name for synced clips")
    func whenSourceAppOrPeerDeviceKnown_thenFactsIncludeOrigin() {
        let copied = Date(timeIntervalSince1970: 1_800_000_000)
        let fromApp = ClipboardItem(
            timestamp: copied, type: .text, sourceAppName: "Xcode", previewText: "let x = 1",
            contentHash: "h1", byteSize: 9, deviceID: "d", sequenceNumber: 1
        )
        fromApp.syncOrigin = "peer-1"
        let appStrings = ClipFacts.factStrings(
            for: fromApp, collectionName: nil, isShown: true, peerDeviceNames: ["peer-1": "Work Mac"]
        )
        #expect(appStrings.first == "Xcode")

        let syncedNoApp = ClipboardItem(
            timestamp: copied, type: .text, sourceAppName: nil, previewText: "hello",
            contentHash: "h2", byteSize: 5, deviceID: "d", sequenceNumber: 2
        )
        syncedNoApp.syncOrigin = "peer-1"
        let peerStrings = ClipFacts.factStrings(
            for: syncedNoApp, collectionName: nil, isShown: true, peerDeviceNames: ["peer-1": "Work Mac"]
        )
        #expect(peerStrings.first == "Synced from Work Mac")
    }
}
