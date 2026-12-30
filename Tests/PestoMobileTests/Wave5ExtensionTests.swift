// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation
import Testing
import UIKit
@testable import PestoCore
@testable import PestoExtensionCore
@testable import PestoMobile

@Suite("Wave 5 extensions: zero-copy envelope, keyboard cleanup, D5 autocomplete & filters, widget downsampling")
@MainActor
struct Wave5ExtensionTests {
    private static func makeEntry(
        id: UUID = UUID(),
        text: String,
        kind: ClipboardType = .text,
        section: QuickInsertEntry.Section = .recent,
        source: String? = "Safari",
        sourceBundleID: String? = "com.apple.mobilesafari",
        fromAnotherDevice: Bool = false,
        date: Date = .now
    )
    -> QuickInsertEntry {
        QuickInsertEntry(
            id: id,
            section: section,
            kind: kind,
            title: String(text.prefix(40)),
            text: text,
            expandsOnInsert: false,
            fromAnotherDevice: fromAnotherDevice,
            date: date,
            source: source,
            sourceBundleID: sourceBundleID
        )
    }

    @Test("K2: SealedFileEnvelope.open decrypts sliced non-zero startIndex Data without copying and rejects tampering")
    func whenOpeningSlicedEnvelope_thenSucceedsAndRejectsTampering() throws {
        let key = SymmetricKey(size: .bits256)
        let snapshot = ShareCollectionsSnapshot(entries: [
            .init(id: UUID(), name: "Work", symbolName: "folder", colorHex: "#2F7A49")
        ])
        let sealed = try SealedFileEnvelope.seal(snapshot, as: .shareCollections, with: key)
        var padded = Data([0xAA, 0xBB, 0xCC, 0xDD])
        padded.append(sealed)
        let slice = padded.dropFirst(4)
        #expect(slice.startIndex == 4)

        let opened = try SealedFileEnvelope.open(
            ShareCollectionsSnapshot.self, from: slice, as: .shareCollections, with: key
        )
        #expect(opened == snapshot)

        var tampered = Data(sealed)
        tampered[tampered.count - 1] ^= 0xFF
        #expect(throws: SealedFileError.wrongKey) {
            _ = try SealedFileEnvelope.open(
                ShareCollectionsSnapshot.self, from: tampered, as: .shareCollections, with: key
            )
        }
    }

    @Test("K3: KeyboardDarwinRegistry returns nil after unregister and never retains controller strongly")
    func whenDarwinObserverUnregistersOrDeallocates_thenRegistryReturnsNil() throws {
        var controller: KeyboardViewController? = KeyboardViewController()
        let token = try KeyboardDarwinRegistry.register(#require(controller))
        #expect(KeyboardDarwinRegistry.controller(for: token) === controller)

        KeyboardDarwinRegistry.unregister(token)
        #expect(KeyboardDarwinRegistry.controller(for: token) == nil)

        let token2 = try KeyboardDarwinRegistry.register(#require(controller))
        controller = nil
        #expect(KeyboardDarwinRegistry.controller(for: token2) == nil)
        KeyboardDarwinRegistry.unregister(token2)
    }

    @Test("K3: AppIconImages caches decoded UIImage in O(1) and refreshes when icon bytes change")
    func whenAppIconCached_thenReusesInstanceAndUpdatesOnChange() throws {
        AppIconImages.removeAll()
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let pngA = UIGraphicsImageRenderer(size: CGSize(width: 24, height: 24), format: format).pngData { ctx in
            UIColor.systemGreen.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 24, height: 24))
        }
        let pngB = UIGraphicsImageRenderer(size: CGSize(width: 24, height: 24), format: format).pngData { ctx in
            UIColor.systemBlue.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 24, height: 24))
        }

        let first = try #require(AppIconImages.image(for: "com.example.app", data: pngA))
        let second = try #require(AppIconImages.image(for: "com.example.app", data: pngA))
        #expect(first === second)

        let updated = try #require(AppIconImages.image(for: "com.example.app", data: pngB))
        #expect(updated !== first)
        AppIconImages.removeAll()
    }

    @Test("D5-Keyboard: KeyboardShelfFilter.asked honors remoteOnly and fails closed on sensitiveOnly")
    func whenAskedFilterSpecifiesRemoteOrSensitive_thenKeyboardFiltersAccurately() {
        let local = Self.makeEntry(text: "Local note", fromAnotherDevice: false)
        let remote = Self.makeEntry(text: "Synced from Mac", fromAnotherDevice: true)
        let set = QuickInsertSet(createdAt: .now, entries: [local, remote], keyboardEnabled: true)
        let menu = KeyboardMenu(hasFullAccess: true) { set }

        let remoteFilter = KeyboardShelfFilter.asked(
            question: "synced clips",
            query: AskPestoQuery(keywords: "", types: [], range: .all, remoteOnly: true)
        )
        #expect(remoteFilter.entries(in: menu).map(\.id) == [remote.id])

        let secretFilter = KeyboardShelfFilter.asked(
            question: "secrets",
            query: AskPestoQuery(keywords: "", types: [], range: .all, sensitiveOnly: true)
        )
        #expect(secretFilter.entries(in: menu).isEmpty)
    }

    @Test("D5: from: matches multi-word display names with spaces removed in Keyboard and AutoFill")
    func whenSearchingFromMultiWordApp_thenMatchesCompactDisplayName() {
        let vscode = Self.makeEntry(
            text: "let x = 1",
            kind: .code,
            source: "Visual Studio Code",
            sourceBundleID: "com.microsoft.VSCode"
        )
        let notes = Self.makeEntry(text: "Grocery list", source: "Notes", sourceBundleID: "com.apple.mobilenotes")
        let set = QuickInsertSet(
            createdAt: .now, entries: [vscode, notes], keyboardEnabled: true, autoFillEnabled: true
        )

        let kbMenu = KeyboardMenu(hasFullAccess: true) { set }
        #expect(kbMenu.entries(matching: "from:visualstudiocode").map(\.id) == [vscode.id])
        #expect(kbMenu.entries(matching: "from:visual").map(\.id) == [vscode.id])

        let afMenu = QuickInsertMenu(set: set)
        let groups = afMenu.groups(matching: "from:visualstudiocode")
        #expect(groups.flatMap(\.entries).map(\.id) == [vscode.id])
    }

    @Test("D5-Keyboard: KeyboardTokenAutocomplete suggests only present kinds/sources and replaces trailing token")
    func whenTypingAtOrFromPrefix_thenSuggestsOnlyAvailableTokens() {
        let code = Self.makeEntry(
            text: "let value = 1",
            kind: .code,
            section: .pinned,
            source: "Visual Studio Code",
            sourceBundleID: "com.microsoft.VSCode"
        )
        let set = QuickInsertSet(createdAt: .now, entries: [code], keyboardEnabled: true)
        let menu = KeyboardMenu(hasFullAccess: true) { set }

        #expect(KeyboardTokenAutocomplete.suggestions(for: "hello", in: menu).isEmpty)
        #expect(KeyboardTokenAutocomplete.suggestions(for: "@code ", in: menu).isEmpty)

        let atHints = KeyboardTokenAutocomplete.suggestions(for: "@", in: menu)
        #expect(atHints.contains { $0.token == "@pinned" })
        #expect(atHints.contains { $0.token == "@code" })
        #expect(!atHints.contains { $0.token == "@image" })
        #expect(!atHints.contains { $0.token == "@color" })

        let fromHints = KeyboardTokenAutocomplete.suggestions(for: "print from:vis", in: menu)
        #expect(fromHints.map(\.token) == ["from:visualstudiocode"])

        if let hint = fromHints.first {
            let replaced = KeyboardTokenAutocomplete.replacingTrailingToken(in: "print from:vis", with: hint)
            #expect(replaced == "print from:visualstudiocode ")
        }
    }

    @Test("E2: WidgetPicture.downsampledImage bounds large PNGs to exact tile pixel ceiling")
    func whenWidgetDownsamplesLargePNG_thenStaysWithinTargetMaxPixel() throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let largePNG = UIGraphicsImageRenderer(size: CGSize(width: 1200, height: 900), format: format).pngData { ctx in
            UIColor.systemTeal.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 1200, height: 900))
        }

        let downsampled = try #require(WidgetPicture.downsampledImage(from: largePNG, maxPixel: 360))
        let maxSide = max(downsampled.size.width * downsampled.scale, downsampled.size.height * downsampled.scale)
        #expect(maxSide <= 360)
        #expect(maxSide >= 350)
    }

    @Test("Review fix: KeyboardTokenAutocomplete deduplicates cross-platform apps sharing a display name")
    func whenMacAndIOSSafariBothPresent_thenFromHintsAreDeduplicated() {
        let macSafari = Self.makeEntry(text: "https://apple.com", source: "Safari", sourceBundleID: "com.apple.Safari")
        let iosSafari = Self.makeEntry(
            text: "https://swift.org", source: "Safari", sourceBundleID: "com.apple.mobilesafari"
        )
        let set = QuickInsertSet(createdAt: .now, entries: [macSafari, iosSafari], keyboardEnabled: true)
        let menu = KeyboardMenu(hasFullAccess: true) { set }

        let hints = KeyboardTokenAutocomplete.suggestions(for: "from:", in: menu)
        #expect(hints.map(\.token) == ["from:safari"])
    }

    @Test("Review fix: QuickInsertCardFace equality distinguishes same-length PNG icons via fastFingerprint")
    func whenTwoIconsSharePNGHeaderAndByteCount_thenCardEqualityDistinguishesThem() {
        let pngHeader = Data([
            0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
            0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52
        ])
        let iconA = pngHeader + Data(repeating: 0x11, count: 64)
        let iconB = pngHeader + Data(repeating: 0x22, count: 64)
        #expect(iconA.count == iconB.count)
        #expect(iconA.prefix(16) == iconB.prefix(16))

        let entry = Self.makeEntry(text: "Hello")
        let cardA = QuickInsertCardFace(
            entry: entry, size: CGSize(width: 144, height: 79), theme: .brand, appIcon: iconA
        )
        let cardB = QuickInsertCardFace(
            entry: entry, size: CGSize(width: 144, height: 79), theme: .brand, appIcon: iconB
        )
        #expect(cardA != cardB)
    }

    @Test("Review fix: predecodeInParallel coalesces onReady to a single callback across multiple images")
    func whenPredecodingMultipleImages_thenOnReadyFiresOnce() async {
        KeyboardThumbnails.shared.removeAll()
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let png = UIGraphicsImageRenderer(size: CGSize(width: 40, height: 40), format: format).pngData { ctx in
            UIColor.systemGreen.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 40, height: 40))
        }
        let entries = (0..<3).map { index in
            QuickInsertEntry(
                id: UUID(),
                section: .recent,
                kind: .image,
                title: "Photo \(index)",
                text: "",
                expandsOnInsert: false,
                thumbnail: png
            )
        }
        let generation = KeyboardThumbnails.shared.currentGeneration
        var callbackCount = 0
        await KeyboardThumbnails.shared.predecodeInParallel(
            for: entries,
            key: SymmetricKey(size: .bits256),
            expectedGeneration: generation
        ) {
            callbackCount += 1
        }
        #expect(callbackCount == 1)
        for entry in entries {
            #expect(KeyboardThumbnails.shared.cachedPicture(for: entry.id) != nil)
        }
        KeyboardThumbnails.shared.removeAll()
    }
}
