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
    static let marketingLongText = "Pesto night at Dana’s, Friday at 7:00 pm. Bring the basil, not the blender."
    static let marketingNoteText = "Packing list: passport, charger, mortar (carry-on)"
    static let marketingCodeText = "func blend(_ basil: [Leaf], nuts: PineNuts) -> Pesto {\n"
        + "    // Never \"pestos\". Toast the nuts first.\n"
        + "    Pesto(leaves: basil.map(\\.crushed), nuts: nuts, oil: .olive)\n}"
    static let marketingSnippetTitle = "Dinner invite"
    static let marketingSnippetText = "Pesto night at {{input:Host}}’s on {{choice:Day options=\"Friday|Saturday\"}}. "
        + "Please bring {{input:Ingredient default=\"pine nuts\"}}."
    static let pinnedID = UUID(uuidString: "5E3D0A51-0000-4000-8000-000000000001") ?? UUID()
    static let filedID = UUID(uuidString: "5E3D0A51-0000-4000-8000-000000000002") ?? UUID()
    static let dinnerTextID = UUID(uuidString: "5E3D0A51-0000-4000-8000-000000000003") ?? UUID()
    static let snippetID = UUID(uuidString: "5E3D0A51-0000-4000-8000-000000000004") ?? UUID()
    static let marketingNoteID = UUID(uuidString: "5E3D0A51-0000-4000-8000-000000000005") ?? UUID()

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
               pictureOfText(lines: profile == .marketing ? marketingPictureWords : pictureWords),
               typeIdentifier: UTType.png.identifier,
               at: .now.addingTimeInterval(-2)
           )
        {
            try? await service.ingest(capture)
        }
        await service.waitForBackgroundWork()
        await arrange(state, profile: profile)
    }

    /// `PESTO_UITEST_EXTRA_CLIPS=<n>` adds n plain notes, so a UI test can scroll the grid.
    private static var extraClipCount: Int {
        ProcessInfo.processInfo.environment["PESTO_UITEST_EXTRA_CLIPS"].flatMap(Int.init) ?? 0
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
        if profile == .marketing {
            _ = await state.convertToSnippet(
                id: snippetID, title: marketingSnippetTitle, text: marketingSnippetText
            )
            state.dismissUndoOffer()
        }
        fileSeedItems(
            state: state, context: context, tripBoard: board, dinnerBoard: dinnerBoard, profile: profile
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
        dinnerBoard: ClipCollection?,
        profile: SeedProfile
    ) {
        let tripIDs: [UUID] = profile == .marketing ? [filedID, pinnedID, marketingNoteID] : (
            ProcessInfo.processInfo.environment["PESTO_UITEST_REORDER_COLLECTION"] == "1"
                ? [filedID, pinnedID]
                : [filedID]
        )
        for targetID in tripIDs {
            if let item = fetchItem(id: targetID, in: context) {
                state.moveToCollection(item, collectionID: tripBoard.id)
            }
        }
        if profile == .marketing, let dinnerBoard {
            for targetID in [dinnerTextID, snippetID] {
                if let item = fetchItem(id: targetID, in: context) {
                    state.moveToCollection(item, collectionID: dinnerBoard.id)
                }
            }
        }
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
            (ClipCapture.picture(picture(width: 240, height: 240), typeIdentifier: png, at: earlier(11)), nil),
            (ClipCapture.picture(picture(width: 360, height: 240), typeIdentifier: png, at: earlier(10)), nil),
            (ClipCapture.text(marketingNoteText, at: earlier(9)), marketingNoteID),
            (ClipCapture.text(marketingSnippetText, at: earlier(8)), snippetID),
            (ClipCapture.text(secretText, at: earlier(7)), nil),
            (ClipCapture.text(marketingCodeText, at: earlier(6)), nil),
            (ClipCapture.text(linkText, at: earlier(5)), filedID),
            (ClipCapture.text(marketingLongText, at: earlier(4)), dinnerTextID),
            (ClipCapture.text(colorText, at: earlier(3)), nil),
            (ClipCapture.text(shortText, at: earlier(1)), pinnedID)
        ]
        return list.compactMap { capture, id in capture.map { ($0, id) } }
    }

    static let pictureWords = ["Boarding pass", "Flight PS 404", "Gate B7", "Seat 14A"]
    static let marketingPictureWords = ["Boarding pass", "Flight PS 404", "Gate B7 · Genoa", "Seat 14A · Extra basil"]

    private static func pictureOfText(lines: [String]) -> Data {
        let size = CGSize(width: 720, height: 480)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).pngData { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            let attributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 44, weight: .semibold), .foregroundColor: UIColor.black
            ]
            for (row, line) in lines.enumerated() {
                line.draw(at: CGPoint(x: 44, y: 44 + CGFloat(row) * 102), withAttributes: attributes)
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
