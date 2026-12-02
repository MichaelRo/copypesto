// SPDX-License-Identifier: MIT
#if DEBUG
import Foundation
import os
import PestoCore
import SwiftData
import UIKit
import UniformTypeIdentifiers

/// A clip of each kind for a `-UITestMode` launch, added through ingest like any capture, then one pinned and one in a
/// collection through the app's own actions. A launch with `PESTO_UITEST_SEED=empty` starts with none, and
/// `PESTO_UITEST_JWT=1` adds a token and `PESTO_UITEST_PICTURE_TEXT=1` a picture with printed words in it.
enum MobileSeed {
    private static let logger = Logger(subsystem: AppIdentity.logSubsystem, category: "MobileSeed")
    static let noteText = "Packing list: passport, charger, the blue notebook"
    static let shortText = "Gate B7"
    static let linkText = "https://copypesto.net/guide/"
    static let colorText = "#3F7D4E"
    static let secretText = "ghp_8fK2mQ9xLr4TzW7nB1vC6yH3sJ5dE0aGpU2i"
    static let jwtText = "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9."
        + "eyJzdWIiOiJwZXN0byIsIm5hbWUiOiJBZGEgTG92ZWxhY2UifQ.c2lnbmF0dXJlLWJ5dGVz"
    static let codeText = "func blend(_ basil: [Leaf]) -> Pesto {\n    let crushed = basil.map(\\.crushed)\n"
        + "    return Pesto(leaves: crushed, oil: .olive)\n}"
    static let longText = "Pesto night at Dana's, Friday at 7:00 pm. Bring the basil and the pecorino. "
        + "Toast the pine nuts first, crush the basil with sea salt and garlic in the mortar, "
        + "then fold in the cheese and the oil at the very end."
    static let collectionName = "Trip"
    static let dinnerCollectionName = "Dinner"
    static let marketingShortText = "Gate B7"
    static let marketingColorAccent = "#C85A32"
    static let marketingColorGold = "#D4A843"
    static let marketingNoteText = "Packing list for Genoa: passport, charger, mortar "
        + "(carry-on only, security asked questions last time)."
    static let marketingCodeText = "func crush(_ basil: [Leaf]) -> Pesto {\n"
        + "    // Toast the pine nuts first.\n"
        + "    // Never call it \"pestos\".\n"
        + "    Pesto(leaves: basil, oil: .olive)\n}"
    static let marketingGitCommand = "git log --oneline -n 10 --graph"
    static let marketingCurlCommand = "curl -sI https://copypesto.net | head -n 5"
    static let marketingSwiftLink = "https://swift.org/documentation/"
    static let marketingStandupNote = "Standup notes: iOS 1.9 archive uploaded, iPad sidebar aligned, "
        + "submit to App Review tonight."
    static let marketingAddressNote = "Via XX Settembre 42, 16121 Genova GE, Italy"
    static let marketingGroceryNote = "Grab toasted pine nuts, aged Parmigiano, and Ligurian olive oil "
        + "on the way home."
    static let marketingBasilMeasure = "120g basil"
    static let marketingRecipeFile = "file:///Users/demo/Documents/genoa-pesto-recipe.pdf"
    static let marketingTokensFile = "file:///Users/demo/Design/Design-Tokens-v2.json"
    static let marketingSnippetTitle = "Dinner invite"
    static let marketingSnippetText = "Pesto night at {{input:Host}}’s on {{choice:Day options=\"Friday|Saturday\"}}. "
        + "Bring {{input:Ingredient default=\"fresh basil\"}}, leave the blender at home."
    static let pinnedID = UUID(uuidString: "5E3D0A51-0000-4000-8000-000000000001") ?? UUID()
    static let filedID = UUID(uuidString: "5E3D0A51-0000-4000-8000-000000000002") ?? UUID()
    static let dinnerArtID = UUID(uuidString: "5E3D0A51-0000-4000-8000-000000000003") ?? UUID()
    static let snippetID = UUID(uuidString: "5E3D0A51-0000-4000-8000-000000000004") ?? UUID()
    static let marketingNoteID = UUID(uuidString: "5E3D0A51-0000-4000-8000-000000000005") ?? UUID()
    static let boardingPassID = UUID(uuidString: "5E3D0A51-0000-4000-8000-000000000006") ?? UUID()
    static let basilColorID = UUID(uuidString: "5E3D0A51-0000-4000-8000-000000000007") ?? UUID()
    static let secretID = UUID(uuidString: "5E3D0A51-0000-4000-8000-000000000008") ?? UUID()
    static let codeID = UUID(uuidString: "5E3D0A51-0000-4000-8000-000000000009") ?? UUID()
    static let recipeFileID = UUID(uuidString: "5E3D0A51-0000-4000-8000-00000000000A") ?? UUID()
    static let accentColorID = UUID(uuidString: "5E3D0A51-0000-4000-8000-00000000000B") ?? UUID()
    static let gitCodeID = UUID(uuidString: "5E3D0A51-0000-4000-8000-00000000000C") ?? UUID()
    static let swiftLinkID = UUID(uuidString: "5E3D0A51-0000-4000-8000-00000000000D") ?? UUID()
    static let standupNoteID = UUID(uuidString: "5E3D0A51-0000-4000-8000-00000000000E") ?? UUID()
    static let goldColorID = UUID(uuidString: "5E3D0A51-0000-4000-8000-00000000000F") ?? UUID()
    static let curlCodeID = UUID(uuidString: "5E3D0A51-0000-4000-8000-000000000010") ?? UUID()
    static let addressNoteID = UUID(uuidString: "5E3D0A51-0000-4000-8000-000000000011") ?? UUID()
    static let tokensFileID = UUID(uuidString: "5E3D0A51-0000-4000-8000-000000000012") ?? UUID()
    static let basilMeasureID = UUID(uuidString: "5E3D0A51-0000-4000-8000-000000000013") ?? UUID()
    static let cardPictureID = UUID(uuidString: "5E3D0A51-0000-4000-8000-000000000015") ?? UUID()
    static let groceryNoteID = UUID(uuidString: "5E3D0A51-0000-4000-8000-000000000014") ?? UUID()

    @MainActor
    static func runIfAsked(state: MobileAppState, configuration: RuntimeConfiguration = .current) async {
        guard configuration.mode == .uiTest, configuration.seed != .empty,
              let service = state.storageService else { return }
        if !isSeeded(state) { await seed(state, service: service, profile: configuration.seed) }
        if let copied = ProcessInfo.processInfo.environment["PESTO_UITEST_CLIPBOARD"] {
            MobileClipboard.simulateExternalCopy(copied)
            AppDefaults.store.set(-1, for: Setting.lastSeenPasteboardChange)
            await state.clipboardDidBecomeActive()
        }
    }

    /// A relaunch on the same store (light, then dark) must not pin twice or add a second collection.
    @MainActor
    private static func isSeeded(_ state: MobileAppState) -> Bool {
        guard let context = state.historyContainer?.mainContext else { return false }
        let id = pinnedID
        var descriptor = FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return ((try? context.fetchCount(descriptor)) ?? 0) > 0
    }

    @MainActor
    private static func seed(_ state: MobileAppState, service: StorageService, profile: SeedProfile) async {
        if profile == .marketing {
            let peerDevice = UIDevice.current.userInterfaceIdiom == .pad ? "iPhone" : "iPad"
            state.debugPeerDeviceNames = ["seed-mac": "Mac", "seed-peer": peerDevice]
            AppDefaults.store.set(true, for: Setting.linkPreviews)
            try? LinkPreviewImageStore().save(MobileSeedArt.linkPreview(), for: filedID)
        }
        let seedCaptures = profile == .marketing ? marketingCaptures(now: .now) : captures(now: .now)
        for (capture, id) in seedCaptures {
            do {
                try await service.ingest(capture, preferredItemID: id)
            } catch {
                logger.error("A seed clip was not added: \(error.localizedDescription, privacy: .public)")
            }
        }
        for number in 0..<extraClipCount {
            let text = "Filler clip \(number): a line to make the grid scroll"
            guard let capture = ClipCapture.text(text, at: .now) else { continue }
            try? await service.ingest(capture)
        }
        if ProcessInfo.processInfo.environment["PESTO_UITEST_JWT"] == "1",
           let capture = ClipCapture.text(jwtText, at: .now)
        {
            try? await service.ingest(capture)
        }
        if ProcessInfo.processInfo.environment["PESTO_UITEST_PICTURE_TEXT"] == "1",
           let capture = ClipCapture.picture(
               profile == .marketing ? MobileSeedArt.boardingPass() : pictureOfText(),
               typeIdentifier: UTType.png.identifier,
               at: .now.addingTimeInterval(profile == .marketing ? -90 : -2)
           )
        {
            let captureWithMethod = profile == .marketing && UIDevice.current.userInterfaceIdiom != .pad
                ? capture.with(captureMethod: .paste)
                : capture
            try? await service.ingest(
                captureWithMethod,
                preferredItemID: profile == .marketing ? boardingPassID : nil
            )
        }
        if ProcessInfo.processInfo.environment["PESTO_UITEST_PICTURE_CARD"] == "1",
           let capture = ClipCapture.picture(
               pictureOfCard(), typeIdentifier: UTType.png.identifier, at: .now.addingTimeInterval(-1)
           )
        {
            try? await service.ingest(capture, preferredItemID: cardPictureID)
        }
        await service.waitForBackgroundWork()
        await arrange(state, profile: profile)
    }

    /// `PESTO_UITEST_EXTRA_CLIPS=<n>` adds n plain notes, so a UI test can scroll the grid.
    private static var extraClipCount: Int {
        ProcessInfo.processInfo.environment["PESTO_UITEST_EXTRA_CLIPS"].flatMap(Int.init) ?? 0
    }

    private struct MarketingBoards {
        let dinner: ClipCollection?
        let work: ClipCollection?
        let design: ClipCollection?
        let dev: ClipCollection?
    }

    @MainActor
    private static func arrange(_ state: MobileAppState, profile: SeedProfile) async {
        await state.togglePin(pinnedID)
        state.dismissAutoFillTip()
        AppDefaults.store.set(false, for: Setting.autoFillTipShown)
        guard let board = state.addCollection(named: collectionName, existing: []),
              let context = state.historyContainer?.mainContext else { return }
        let dinnerBoard = profile == .marketing
            ? state.addCollection(named: dinnerCollectionName, existing: [board])
            : nil
        var marketingBoards = MarketingBoards(dinner: dinnerBoard, work: nil, design: nil, dev: nil)
        if profile == .marketing {
            var existing = [board] + (dinnerBoard.map { [$0] } ?? [])
            let work = state.addCollection(named: "Work", existing: existing)
            if let work { existing.append(work) }
            let design = state.addCollection(named: "Design", existing: existing)
            if let design { existing.append(design) }
            let dev = state.addCollection(named: "Dev", existing: existing)
            marketingBoards = MarketingBoards(dinner: dinnerBoard, work: work, design: design, dev: dev)

            _ = await state.convertToSnippet(
                id: snippetID, title: marketingSnippetTitle, text: marketingSnippetText
            )
            state.dismissUndoOffer()
            applyMarketingProvenance(state: state, context: context)
        }
        fileSeedItems(
            state: state, context: context, tripBoard: board,
            marketingBoards: marketingBoards, profile: profile
        )
        if ProcessInfo.processInfo.environment["PESTO_UITEST_SCROLL_COLLECTIONS"] == "1" {
            var existing = [board]
            for number in 1...10 {
                if let added = state.addCollection(named: "Collection \(number)", existing: existing) {
                    existing.append(added)
                }
            }
        }
        state.historyStore?.refresh()
    }

    @MainActor
    private static func fileSeedItems(
        state: MobileAppState,
        context: ModelContext,
        tripBoard: ClipCollection,
        marketingBoards: MarketingBoards,
        profile: SeedProfile
    ) {
        let tripIDs: [UUID] = profile == .marketing ? [filedID, pinnedID, marketingNoteID, addressNoteID] : (
            ProcessInfo.processInfo.environment["PESTO_UITEST_REORDER_COLLECTION"] == "1"
                ? [filedID, pinnedID]
                : [filedID]
        )
        for targetID in tripIDs {
            if let item = fetchItem(id: targetID, in: context) {
                state.moveToCollection(item, collectionID: tripBoard.id)
            }
        }
        guard profile == .marketing else { return }
        let groups: [(ClipCollection?, [UUID])] = [
            (marketingBoards.dinner, [dinnerArtID, snippetID, recipeFileID, groceryNoteID]),
            (marketingBoards.work, [standupNoteID, basilMeasureID]),
            (marketingBoards.design, [basilColorID, accentColorID, goldColorID, tokensFileID]),
            (marketingBoards.dev, [secretID, codeID, gitCodeID, swiftLinkID, curlCodeID])
        ]
        for (collection, ids) in groups {
            guard let collection else { continue }
            for targetID in ids {
                if let item = fetchItem(id: targetID, in: context) {
                    state.moveToCollection(item, collectionID: collection.id)
                }
            }
        }
    }

    @MainActor
    private static func applyMarketingProvenance(state _: MobileAppState, context: ModelContext) {
        let sourceApps: [(UUID, String)] = [
            (basilColorID, "Figma"),
            (accentColorID, "Figma"),
            (goldColorID, "Figma"),
            (filedID, "Safari"),
            (swiftLinkID, "Safari"),
            (addressNoteID, "Safari"),
            (codeID, "Xcode"),
            (gitCodeID, "Terminal"),
            (curlCodeID, "Terminal"),
            (recipeFileID, "Finder"),
            (tokensFileID, "Finder")
        ]
        for (id, appName) in sourceApps {
            fetchItem(id: id, in: context)?.sourceAppName = appName
        }

        var syncedIDs: [(UUID, String)] = [
            (pinnedID, "seed-mac"),
            (secretID, "seed-mac"),
            (standupNoteID, "seed-mac"),
            (basilMeasureID, "seed-mac"),
            (groceryNoteID, "seed-peer")
        ]
        if UIDevice.current.userInterfaceIdiom == .pad {
            syncedIDs.append((boardingPassID, "seed-peer"))
        }
        for (id, origin) in syncedIDs {
            fetchItem(id: id, in: context)?.syncOrigin = origin
        }

        if let linkItem = fetchItem(id: filedID, in: context) {
            linkItem.updateMetadata {
                $0.ogTitle = "Pesto User Guide"
                $0.ogSiteName = "copypesto.net"
            }
            try? LinkPreviewImageStore().save(MobileSeedArt.linkPreview(), for: filedID)
        }
        try? context.saveOrRollback()
    }

    @MainActor
    private static func fetchItem(id: UUID, in context: ModelContext) -> ClipboardItem? {
        var descriptor = FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        do {
            return try context.fetch(descriptor).first
        } catch {
            logger.error("The seed clip was not filed: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    /// Oldest first, a second apart, so the library's order is the same on every launch.
    static func captures(now: Date) -> [(PasteboardCapture, UUID?)] {
        let earlier = { (seconds: Double) in now.addingTimeInterval(-seconds) }
        let png = UTType.png.identifier
        let list: [(PasteboardCapture?, UUID?)] = [
            (ClipCapture.picture(picture(width: 240, height: 240), typeIdentifier: png, at: earlier(10)), nil),
            (ClipCapture.picture(picture(width: 360, height: 240), typeIdentifier: png, at: earlier(9)), nil),
            (ClipCapture.text(longText, at: earlier(8)), nil),
            (ClipCapture.text(codeText, at: earlier(7)), nil),
            (ClipCapture.text(secretText, at: earlier(6)), nil),
            (ClipCapture.text(colorText, at: earlier(5)), nil),
            (ClipCapture.text(linkText, at: earlier(4)), filedID),
            (ClipCapture.text(shortText, at: earlier(3)), pinnedID),
            (ClipCapture.text(noteText, at: earlier(1)), nil)
        ]
        return list.compactMap { capture, id in capture.map { ($0, id) } }
    }

    static func marketingCaptures(now: Date) -> [(PasteboardCapture, UUID?)] {
        let earlier = { (seconds: Double) in now.addingTimeInterval(-seconds) }
        let png = UTType.png.identifier
        let list: [(PasteboardCapture?, UUID?)] = [
            (ClipCapture.text(marketingGroceryNote, at: earlier(82_800)), groceryNoteID),
            (ClipCapture.text(marketingBasilMeasure, at: earlier(75_600)), basilMeasureID),
            (fileCapture(marketingTokensFile, at: earlier(64_800)), tokensFileID),
            (ClipCapture.text(marketingAddressNote, at: earlier(50_400)), addressNoteID),
            (ClipCapture.text(marketingCurlCommand, at: earlier(36_000)), curlCodeID),
            (ClipCapture.text(marketingColorGold, at: earlier(28_800)), goldColorID),
            (ClipCapture.text(marketingStandupNote, at: earlier(21_600)), standupNoteID),
            (ClipCapture.text(marketingSwiftLink, at: earlier(18_000)), swiftLinkID),
            (ClipCapture.text(marketingGitCommand, at: earlier(14_400)), gitCodeID),
            (ClipCapture.text(marketingSnippetText, at: earlier(10_800))?.with(captureMethod: .note), snippetID),
            (ClipCapture.text(marketingColorAccent, at: earlier(7200)), accentColorID),
            (fileCapture(marketingRecipeFile, at: earlier(5400)), recipeFileID),
            (ClipCapture.text(marketingCodeText, at: earlier(3600)), codeID),
            (ClipCapture.text(linkText, at: earlier(2520)), filedID),
            (
                ClipCapture.picture(MobileSeedArt.pestoJar(), typeIdentifier: png, at: earlier(1740))?
                    .with(captureMethod: .share),
                dinnerArtID
            ),
            (ClipCapture.text(marketingNoteText, at: earlier(840))?.with(captureMethod: .note), marketingNoteID),
            (ClipCapture.text(secretText, at: earlier(480)), secretID),
            (ClipCapture.text(colorText, at: earlier(240)), basilColorID),
            (ClipCapture.text(marketingShortText, at: earlier(30)), pinnedID)
        ]
        return list.compactMap { capture, id in capture.map { ($0, id) } }
    }

    private static func fileCapture(_ urlString: String, at date: Date) -> PasteboardCapture {
        let payload = Data(urlString.utf8)
        return PasteboardCapture(
            typeIdentifier: UTType.fileURL.identifier,
            payload: payload,
            payloadString: urlString,
            timestamp: date,
            contentHash: ClipCapture.hash(of: payload)
        )
    }

    static let pictureWords = ["Boarding pass", "Flight PS 404", "Gate B7", "Seat 14A"]

    private static func pictureOfText() -> Data {
        let size = CGSize(width: 720, height: 480)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).pngData { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            let attributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 56, weight: .semibold), .foregroundColor: UIColor.black
            ]
            for (row, line) in pictureWords.enumerated() {
                line.draw(at: CGPoint(x: 48, y: 40 + CGFloat(row) * 108), withAttributes: attributes)
            }
        }
    }

    /// A bank card photographed: its number printed in two lines of two groups, as text recognition reads it (ADR
    /// 0091).
    /// `PESTO_UITEST_PICTURE_CARD=1`, with `PESTO_UITEST_READ_PICTURES=1` so the picture is read.
    private static func pictureOfCard() -> Data {
        let size = CGSize(width: 720, height: 480)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).pngData { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            let attributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedSystemFont(ofSize: 72, weight: .semibold), .foregroundColor: UIColor.black
            ]
            for (row, line) in ["4242 4242", "4242 4242"].enumerated() {
                line.draw(at: CGPoint(x: 48, y: 60 + CGFloat(row) * 150), withAttributes: attributes)
            }
        }
    }

    private static func picture(width: CGFloat, height: CGFloat) -> Data {
        let size = CGSize(width: width, height: height)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).pngData { context in
            UIColor(red: 0.25, green: 0.49, blue: 0.31, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            UIColor(red: 0.96, green: 0.93, blue: 0.82, alpha: 1).setFill()
            let side = min(width, height) * 0.6
            context.cgContext.fillEllipse(in: CGRect(
                x: (width - side) / 2, y: (height - side) / 2, width: side, height: side
            ))
        }
    }
}
#endif
