// SPDX-License-Identifier: MIT
#if DEBUG || PESTO_TEST_HOOKS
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
    /// `PESTO_UITEST_LONG_COLLECTION=1` names the collection with this, for the title that must truncate.
    static let longCollectionName = "Quarterly planning and travel arrangements for the whole team"
    /// `PESTO_UITEST_TITLES=1` gives the filed link its own title beside its page title, and the secret a name.
    static let linkTitle = "Guide notes"
    static let linkPageTitle = "Pesto User Guide"
    static let secretTitle = "Work token"
    static let pinnedID = UUID(uuidString: "5E3D0A51-0000-4000-8000-000000000001") ?? UUID()
    static let filedID = UUID(uuidString: "5E3D0A51-0000-4000-8000-000000000002") ?? UUID()
    static let cardPictureID = UUID(uuidString: "5E3D0A51-0000-4000-8000-000000000015") ?? UUID()

    static var showsMarketingHandoff: Bool {
        let launch = RuntimeConfiguration.current
        return launch.mode == .uiTest && launch.seed == .marketing
            && ProcessInfo.processInfo.environment["PESTO_UITEST_MARKETING_HANDOFF"] == "1"
    }

    static var showsTeaserHandoff: Bool {
        let launch = RuntimeConfiguration.current
        return launch.mode == .uiTest && launch.seed == .teaserDevices
            && ProcessInfo.processInfo.environment["PESTO_UITEST_MARKETING_HANDOFF"] != "0"
    }

    @MainActor
    static func runIfAsked(state: MobileAppState, configuration: RuntimeConfiguration = .current) async {
        guard configuration.mode == .uiTest, configuration.seed != .empty,
              let service = state.storageService else { return }
        defer { tellTheTestItIsDone() }
        if configuration.seed == .realistic {
            await seedRealistic(state, service: service)
        } else {
            #if DEBUG
            if configuration.seed == .marketing {
                await seedMarketing(state, service: service)
            } else if configuration.seed == .teaserDevices {
                await seedTeaserDevices(state, service: service)
            } else if !isSeeded(state) {
                await seed(state, service: service)
            }
            #else
            if !isSeeded(state) {
                await seed(state, service: service)
            }
            #endif
        }
        if let copied = ProcessInfo.processInfo.environment["PESTO_UITEST_CLIPBOARD"] {
            MobileClipboard.simulateExternalCopy(copied)
            AppDefaults.store.set(-1, for: Setting.lastSeenPasteboardChange)
            AppDefaults.store.set(-1, for: Setting.lastConsumedPasteboardChange)
            state.consumedPasteboardChange = nil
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
    private static func seed(_ state: MobileAppState, service: StorageService) async {
        for (capture, id) in captures(now: .now) {
            do {
                try await service.ingest(capture, preferredItemID: id)
            } catch {
                logger.error("A seed clip was not added: \(error.localizedDescription, privacy: .public)")
            }
        }
        for number in 0..<extraClipCount {
            let text = "Filler clip \(number): a line to make the grid scroll"
            guard let capture = ClipCapture.text(text, at: .now) else { continue }
            try? await service.ingest(capture, preferredItemID: fillerID(number))
        }
        if ProcessInfo.processInfo.environment["PESTO_UITEST_OLD_CLIP"] == "1",
           let capture = ClipCapture.text("A note from last week", at: .now.addingTimeInterval(-6 * 86_400))
        {
            try? await service.ingest(capture)
        }
        if ProcessInfo.processInfo.environment["PESTO_UITEST_JWT"] == "1",
           let capture = ClipCapture.text(jwtText, at: .now)
        {
            try? await service.ingest(capture)
        }
        if ProcessInfo.processInfo.environment["PESTO_UITEST_PICTURE_TEXT"] == "1",
           let capture = ClipCapture.picture(
               pictureOfText(),
               typeIdentifier: UTType.png.identifier,
               at: .now.addingTimeInterval(-2)
           )
        {
            try? await service.ingest(capture)
        }
        if ProcessInfo.processInfo.environment["PESTO_UITEST_PICTURE_CARD"] == "1",
           let capture = ClipCapture.picture(
               pictureOfCard(), typeIdentifier: UTType.png.identifier, at: .now.addingTimeInterval(-1)
           )
        {
            try? await service.ingest(capture, preferredItemID: cardPictureID)
        }
        if ProcessInfo.processInfo.environment["PESTO_UITEST_GIF"] == "1",
           let gif = MobileSeedArt.twoColorGIF(),
           let capture = ClipCapture.picture(gif, typeIdentifier: UTType.gif.identifier, at: .now)
        {
            try? await service.ingest(capture)
        }
        await service.waitForBackgroundWork()
        await arrange(state)
    }

    /// `PESTO_UITEST_OLD_CLIP=1` adds one note from six days ago, for a shorter history to take.
    /// `PESTO_UITEST_EXTRA_CLIPS=<n>` adds n plain notes, so a UI test can scroll the grid.
    private static var extraClipCount: Int {
        ProcessInfo.processInfo.environment["PESTO_UITEST_EXTRA_CLIPS"].flatMap(Int.init) ?? 0
    }

    /// `PESTO_UITEST_FILL_COLLECTION=1` files those notes in the collection too, beside its link.
    private static var fillsCollection: Bool {
        ProcessInfo.processInfo.environment["PESTO_UITEST_FILL_COLLECTION"] == "1"
    }

    private static func fillerID(_ number: Int) -> UUID? {
        UUID(uuidString: String(format: "F1110000-0000-0000-0000-%012d", number))
    }

    @MainActor
    private static func seedRealistic(_ state: MobileAppState, service: StorageService) async {
        let directory = AppPaths.supportDirectory
        if state.sourceApps.isEmpty {
            let entries = RealisticSeed.sourceApps.map { record in
                SyncAppCatalog.Entry(
                    bundleID: record.bundleID,
                    name: record.displayName,
                    colorHex: record.dominantColorHex,
                    icon: record.iconData
                )
            }
            state.sourceApps.merge(entries)
        }
        AppDefaults.store.set(false, for: Setting.linkPreviews)
        if let container = state.historyContainer, UITestSupport.readyMarker(in: directory) == nil {
            do {
                let count = RealisticSeed.resolvedCount(defaultCount: RealisticSeed.mobileCount)
                let seeded = try await RealisticSeed.install(
                    container: container, service: service, count: count, showsRemoteOrigin: true
                )
                state.dismissAutoFillTip()
                AppDefaults.store.set(false, for: Setting.autoFillTipShown)
                state.historyStore?.refresh()
                try UITestSupport.markReady(seededCount: seeded, in: directory)
            } catch {
                logger.error(
                    "The realistic history could not be seeded: \(error.localizedDescription, privacy: .public)"
                )
            }
        } else {
            state.dismissAutoFillTip()
        }
        if ProcessInfo.processInfo.environment["PESTO_UITEST_BENCH_KEYBOARD"] == "1" {
            state.keyboardBenchReport = await KeyboardBenchHarness.run(state: state)
        } else if ProcessInfo.processInfo.environment["PESTO_UITEST_KEYBOARD_SANDBOX"] == "1" {
            state.keyboardBenchReport = await KeyboardBenchHarness.prepareLiveSandbox(state: state)
        } else if ProcessInfo.processInfo.environment["PESTO_UITEST_KEYBOARD_SANDBOX_READ"] == "1" {
            state.keyboardBenchReport = KeyboardBenchHarness.readAndCleanupLiveSandbox()
        }
    }

    #if DEBUG
    @MainActor
    private static func seedMarketing(_ state: MobileAppState, service: StorageService) async {
        let directory = AppPaths.supportDirectory
        if state.sourceApps.isEmpty || ProcessInfo.processInfo.environment["PESTO_UITEST_SOURCE_ICONS_DIR"] != nil {
            seedMarketingSourceApps(into: state.sourceApps)
        }
        guard let container = state.historyContainer, UITestSupport.readyMarker(in: directory) == nil else { return }
        do {
            let count = try await MarketingSeed.install(
                opening: .asked, container: container, service: service, showsHandoff: showsMarketingHandoff
            )
            AppDefaults.store.set(true, for: Setting.linkPreviews)
            state.dismissAutoFillTip()
            AppDefaults.store.set(false, for: Setting.autoFillTipShown)
            state.historyStore?.refresh()
            try UITestSupport.markReady(seededCount: count, in: directory)
        } catch {
            logger.error("The marketing history could not be seeded: \(error.localizedDescription, privacy: .public)")
        }
    }

    @MainActor
    private static func seedTeaserDevices(_ state: MobileAppState, service: StorageService) async {
        let directory = AppPaths.supportDirectory
        if state.sourceApps.isEmpty || ProcessInfo.processInfo.environment["PESTO_UITEST_SOURCE_ICONS_DIR"] != nil {
            seedMarketingSourceApps(into: state.sourceApps)
        }
        guard let container = state.historyContainer, UITestSupport.readyMarker(in: directory) == nil else { return }
        do {
            let count = try await TeaserDevicesSeed.install(
                container: container, service: service, showsHandoff: showsTeaserHandoff
            )
            AppDefaults.store.set(false, for: Setting.linkPreviews)
            state.dismissAutoFillTip()
            AppDefaults.store.set(false, for: Setting.autoFillTipShown)
            state.historyStore?.refresh()
            try UITestSupport.markReady(seededCount: count, in: directory)
        } catch {
            logger.error(
                "The teaser devices history could not be seeded: \(error.localizedDescription, privacy: .public)"
            )
        }
    }
    #endif

    @MainActor
    private static func arrange(_ state: MobileAppState) async {
        await pinSample(state)
        let long = ProcessInfo.processInfo.environment["PESTO_UITEST_LONG_COLLECTION"] == "1"
        guard let board = state.addCollection(named: long ? longCollectionName : collectionName, existing: []),
              let context = state.historyContainer?.mainContext else { return }
        let tripIDs = ProcessInfo.processInfo.environment["PESTO_UITEST_REORDER_COLLECTION"] == "1"
            ? [filedID, pinnedID] : [filedID]
        let fillerIDs = fillsCollection ? (0..<extraClipCount).compactMap(fillerID) : []
        for id in tripIDs + fillerIDs {
            if let item = fetchItem(id: id, in: context) { state.moveToCollection(item, collectionID: board.id) }
        }
        if ProcessInfo.processInfo.environment["PESTO_UITEST_SCROLL_COLLECTIONS"] == "1" {
            var existing = [board]
            for number in 1...10 {
                if let added = state.addCollection(named: "Collection \(number)", existing: existing) {
                    existing.append(added)
                }
            }
        }
        if ProcessInfo.processInfo.environment["PESTO_UITEST_TITLES"] == "1" {
            await titleSeededClips(state, context: context)
        }
        state.historyStore?.refresh()
    }

    /// Straight in the store: the app's own Pin would offer the AutoFill tip, which belongs to the test's first pin.
    @MainActor
    private static func pinSample(_ state: MobileAppState) async {
        do {
            _ = try await state.unlockedStorage?.togglePinned(id: pinnedID)
        } catch {
            logger.error("The seed clip was not pinned: \(error.localizedDescription, privacy: .public)")
        }
    }

    @MainActor
    private static func titleSeededClips(_ state: MobileAppState, context: ModelContext) async {
        guard let link = fetchItem(id: filedID, in: context) else { return }
        let secret = (try? context.fetch(FetchDescriptor<ClipboardItem>()))?
            .first { $0.type == .text && $0.sensitivityRaw != nil }
        let editor = state.clipEditor(context: context)
        editor.edit(link) {
            $0.customTitle = linkTitle
            $0.ogTitle = linkPageTitle
            $0.ogSiteName = "copypesto.net"
        }
        if let secret { editor.edit(secret) { $0.customTitle = secretTitle } }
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
    /// 0003).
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

    // Populates `SourceAppCatalogStore` with real host Mac 48×48 PNG app icons when captured on macOS (exported at
    // capture time to a gitignored folder via `scripts/export-marketing-app-icons.swift`), falling back to drawn SF
    // Symbol tiles only when running without host icon files (e.g. headless CI or physical devices).
    #if DEBUG
    @MainActor
    static func seedMarketingSourceApps(into catalog: SourceAppCatalogStore) {
        let symbols: [String: String] = [
            "com.apple.Safari": "safari",
            "com.apple.Notes": "note.text",
            "com.apple.MobileSMS": "message.fill",
            "com.apple.ColorSyncUtility": "paintpalette.fill",
            "com.apple.dt.Xcode": "hammer.fill",
            "com.apple.Terminal": "terminal.fill",
            "com.apple.finder": "folder.fill",
            "com.apple.Preview": "photo.fill",
            "com.apple.mail": "envelope.fill"
        ]
        let entries = TeaserDevicesSeed.sourceApps.map { record -> SyncAppCatalog.Entry in
            let colorHex = record.dominantColorHex
            let symbol = symbols[record.bundleID] ?? "app.fill"
            let icon = loadRealHostAppIcon(bundleID: record.bundleID)
                ?? renderSourceAppIcon(symbol: symbol, colorHex: colorHex)
            return SyncAppCatalog.Entry(
                bundleID: record.bundleID,
                name: record.displayName,
                colorHex: colorHex,
                icon: icon
            )
        }
        catalog.merge(entries)
    }

    private static func loadRealHostAppIcon(bundleID: String) -> Data? {
        var searchDirs: [URL] = []
        if let envDir = ProcessInfo.processInfo.environment["PESTO_UITEST_SOURCE_ICONS_DIR"], !envDir.isEmpty {
            searchDirs.append(URL(fileURLWithPath: envDir, isDirectory: true))
        }
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        searchDirs.append(repoRoot.appendingPathComponent(".build/marketing-source-icons", isDirectory: true))
        for dir in searchDirs {
            let fileURL = dir.appendingPathComponent("\(bundleID).png")
            if let data = BoundedRegularFile.data(at: fileURL, maxBytes: SyncAppCatalog.maxIconBytes),
               SourceAppIcons.isIcon(data)
            {
                return data
            }
        }
        return nil
    }

    private static func renderSourceAppIcon(symbol: String, colorHex: String) -> Data {
        let size = CGSize(width: 32, height: 32)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let parsed = HexColorParser.parse(colorHex)
        let fill = parsed.map { UIColor(red: $0.red, green: $0.green, blue: $0.blue, alpha: 1) } ?? UIColor.systemGray
        return UIGraphicsImageRenderer(size: size, format: format).pngData { _ in
            let rect = CGRect(origin: .zero, size: size)
            fill.setFill()
            UIBezierPath(roundedRect: rect, cornerRadius: 8).fill()
            let config = UIImage.SymbolConfiguration(pointSize: 16, weight: .semibold)
            if let image = UIImage(systemName: symbol, withConfiguration: config)?
                .withTintColor(.white, renderingMode: .alwaysOriginal)
            {
                let drawSize = image.size
                let origin = CGPoint(x: (size.width - drawSize.width) / 2, y: (size.height - drawSize.height) / 2)
                image.draw(in: CGRect(origin: origin, size: drawSize))
            }
        }
    }
    #endif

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

extension MobileSeed {
    /// The cards are on screen before the pin, the collection and the pictures are, and a test that taps in between
    /// fails now and then.
    private static func tellTheTestItIsDone() {
        guard let session = ProcessInfo.processInfo.environment["PESTO_UITEST_SESSION"] else { return }
        let name = CFNotificationName("pesto.uitest.seeded.\(session)" as CFString)
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), name, nil, nil, true)
    }
}
