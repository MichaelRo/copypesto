// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation
import SwiftData
import Testing
@testable import PestoCore

@Suite("The quick-insert set carries the history, text first, and never drops what a picture says")
@MainActor
struct QuickInsertCapacityTests {
    private let secret = "ghp_8fK2mQ9xLr4TzW7nB1vC6yH3sJ5dE0aGpU2i"
    private static let control = "\u{1}"

    private final class Clips {
        let context: ModelContext
        var texts: [UUID: String] = [:]
        var recognized: [UUID: String] = [:]
        private var clock = Date(timeIntervalSince1970: 1_800_000_000)
        private var count = 0

        init() throws {
            context = try ModelContext(ModelContainerSetup.makeInMemory())
        }

        @discardableResult
        func text(_ body: String, pinned: Bool = false, title: String? = nil) -> ClipboardItem {
            make(.text, pinned: pinned, title: title).also { texts[$0.id] = body }
        }

        @discardableResult
        func picture(_ recognizedText: String?, title: String? = nil) -> ClipboardItem {
            make(.image, pinned: false, title: title).also { item in recognized[item.id] = recognizedText }
        }

        private func make(_ type: ClipboardType, pinned: Bool, title: String?) -> ClipboardItem {
            clock += 60
            count += 1
            let item = ClipboardItem(
                type: type, previewText: "", contentHash: UUID().uuidString, byteSize: 10,
                deviceID: "t", sequenceNumber: Int64(count)
            )
            item.timestamp = clock
            item.isPinned = pinned
            item.customTitle = title
            context.insert(item)
            return item
        }

        func reader(revisions: Bool = true) -> QuickInsertSelection.Reader {
            QuickInsertSelection.Reader(
                text: { self.texts[$0.id] },
                thumbnailRevision: { revisions ? "1-\($0.id.uuidString.prefix(8).lowercased())" : nil },
                recognizedText: { self.recognized[$0.id] },
                source: { _ in ("Photos", false) }
            )
        }

        func set(revisions: Bool = true) throws -> QuickInsertSet {
            try QuickInsertSelection.set(in: context, now: .now, reader: reader(revisions: revisions))
        }
    }

    @Test("a picture-heavy history carries every eligible text and every picture's text")
    func whenPicturesAndTextsMix_thenNothingEligibleIsDropped() throws {
        let clips = try Clips()
        for index in 0..<300 {
            clips.text("note number \(index)")
            if index < 40 { clips.picture("receipt for order \(index)") }
        }

        let set = try clips.set()

        #expect(set.entries.count(where: { $0.kind == .text }) == 300)
        let pictures = set.entries.filter { $0.kind == .image }
        #expect(pictures.count == 40)
        #expect(pictures.allSatisfy { $0.recognizedText?.hasPrefix("receipt for order") == true })
    }

    @Test("a thumbnail that cannot be made never costs a picture its recognized text")
    func whenNoThumbnailFits_thenThePictureTextIsStillCarried() throws {
        let clips = try Clips()
        clips.picture("boarding pass gate 12")
        clips.picture(nil)

        let set = try clips.set(revisions: false)

        #expect(set.entries.map(\.recognizedText) == ["boarding pass gate 12"])
        #expect(set.entries.first?.thumbnailRevision == nil)
    }

    @Test("a picture with no text keeps its thumbnail revision, so it is still carried")
    func whenAPictureHasNoText_thenItIsCarriedForItsThumbnail() throws {
        let clips = try Clips()
        clips.picture(nil)

        let entry = try #require(clips.set().entries.first)

        #expect(entry.recognizedText == nil)
        #expect(entry.thumbnailRevision != nil)
        #expect(entry.thumbnail == nil)
    }

    @Test("recognized text over 8 KB is cut, never dropped, and past 512 KB in all each is cut to 1 KB")
    func whenPictureTextIsLong_thenItIsCutNotDropped() throws {
        let clips = try Clips()
        let long = String(repeating: "word ", count: 4000)
        for _ in 0..<QuickInsertPolicy.maxPictures {
            clips.picture(long)
        }

        let set = try clips.set()
        let texts = set.entries.compactMap(\.recognizedText)
        let sizes = texts.map { EncodedText.bytes($0) }

        #expect(texts.count == QuickInsertPolicy.maxPictures)
        #expect(sizes.allSatisfy { $0 <= QuickInsertPolicy.maxPictureTextBytes })
        #expect(sizes.first == QuickInsertPolicy.maxPictureTextBytes)
        #expect(sizes.last.map { $0 <= QuickInsertPolicy.reducedRecognizedTextBytes } == true)
        #expect(
            sizes.reduce(0, +)
                <= QuickInsertPolicy.maxRecognizedTextBytes + QuickInsertPolicy.maxPictures
                * QuickInsertPolicy.reducedRecognizedTextBytes
        )
    }

    @Test("no more than the picture bound is listed")
    func whenThereAreMorePicturesThanTheBound_thenTheNewestAreCarried() throws {
        let clips = try Clips()
        for index in 0..<(QuickInsertPolicy.maxPictures + 10) {
            clips.picture("shot \(index)")
        }

        let set = try clips.set()

        #expect(set.entries.count == QuickInsertPolicy.maxPictures)
        #expect(set.entries.first?.recognizedText == "shot \(QuickInsertPolicy.maxPictures + 9)")
    }

    @Test("500 recent clips are all carried, and the 501st is not")
    func whenFiveHundredClipsAreRecent_thenAllAreCarried() throws {
        let clips = try Clips()
        for index in 0..<(QuickInsertPolicy.maxRecent + 1) {
            clips.text("clip \(index)")
        }

        let set = try clips.set()

        #expect(set.entries.count == 500)
        #expect(set.entries.first?.text == "clip 500")
        #expect(set.entries.last?.text == "clip 1")
    }

    @Test("a clip with a secret, and a picture whose text holds one, get no entry and no sidecar")
    func whenIneligible_thenNeitherEntryNorSidecar() throws {
        let clips = try Clips()
        let kept = clips.picture("a fine caption")
        clips.picture("token \(secret)")
        let covered = clips.picture("covered")
        covered.isNSFW = true
        let pending = clips.picture("pending")
        pending.analysisPending = true
        let expiring = clips.picture("expiring")
        expiring.expiresAt = Date(timeIntervalSince1970: 1_900_000_000)
        clips.text("plain")

        let set = try clips.set()
        let wanted = QuickInsertThumbStore.wanted(for: set, in: clips.context)

        #expect(Set(set.entries.map(\.id)) == Set([kept.id] + set.entries.filter { $0.kind == .text }.map(\.id)))
        #expect(wanted.map(\.id) == [kept.id])
    }

    @Test("with every list at its bound, long titles and control-character picture text still seal")
    func whenEveryBoundIsAtItsMaximum_thenTheSetSealsUnderTheFileBound() throws {
        let clips = try Clips()
        let title = String(repeating: Self.control, count: QuickInsertPolicy.maxTitleCharacters)
        let body = String(repeating: Self.control, count: 40)
        let picture = String(repeating: Self.control, count: 3000)
        for _ in 0..<QuickInsertPolicy.maxPictures {
            clips.picture(picture, title: title)
        }
        for _ in 0..<(QuickInsertPolicy.maxRecent - QuickInsertPolicy.maxPictures) {
            clips.text(body, title: title)
        }
        for _ in 0..<QuickInsertPolicy.maxPinned {
            clips.text(body, pinned: true, title: title)
        }
        for _ in 0..<QuickInsertPolicy.maxSnippets {
            clips.text("{{input:Name}}" + body, pinned: true, title: title)
        }
        let collections = try (0..<QuickInsertPolicy.maxCollections).map { order in
            let board = Pinboard(name: title, symbolName: title, colorHex: "#2F8B4C", sortOrder: order)
            clips.context.insert(board)
            let members = (0..<QuickInsertPolicy.maxCollectionClips).map { _ in clips.text(body, title: title) }
            return QuickInsertSelection.Members(collection: board, items: members)
        }
        let recent = try clips.context.fetch(FetchDescriptor<ClipboardItem>(
            predicate: #Predicate { !$0.isPinned }, sortBy: [SortDescriptor(\.timestamp, order: .reverse)]
        ))
        let pinned = try clips.context.fetch(FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.isPinned }))

        let lists = QuickInsertSelection.lists(
            pinned: pinned, recent: recent, collections: collections, reader: clips.reader()
        )
        let set = QuickInsertSet(createdAt: .now, entries: lists.entries, collections: lists.collections)
        let sealed = try QuickInsertEnvelope.seal(set, with: SymmetricKey(size: .bits256))

        #expect(set.entries.count > 100)
        #expect(sealed.count <= QuickInsertPolicy.maxFileBytes)
    }

    @Test("ordinary clips at every list's bound are all carried and the file is far under its bound")
    func whenEveryListIsFullOfOrdinaryClips_thenAllAreCarried() throws {
        let clips = try Clips()
        for index in 0..<QuickInsertPolicy.maxPinned {
            clips.text("pin \(index)", pinned: true)
        }
        for index in 0..<QuickInsertPolicy.maxSnippets {
            clips.text("snippet {{input:Name}} \(index)", pinned: true)
        }
        for index in 0..<QuickInsertPolicy.maxRecent {
            clips.text("recent \(index)")
        }
        let collections = try (0..<QuickInsertPolicy.maxCollections).map { order in
            let board = Pinboard(name: "Board \(order)", symbolName: "folder", colorHex: "#2F8B4C", sortOrder: order)
            clips.context.insert(board)
            let members = (0..<QuickInsertPolicy.maxCollectionClips).map { clips.text("member \(order) \($0)") }
            return QuickInsertSelection.Members(collection: board, items: members)
        }
        let all = try clips.context.fetch(FetchDescriptor<ClipboardItem>(sortBy: [SortDescriptor(
            \.timestamp,
            order: .reverse
        )]))
        let members = Set(collections.flatMap(\.items).map(\.id))
        let lists = QuickInsertSelection.lists(
            pinned: all.filter(\.isPinned), recent: all.filter { !$0.isPinned && !members.contains($0.id) },
            collections: collections, reader: clips.reader()
        )
        let set = QuickInsertSet(createdAt: .now, entries: lists.entries, collections: lists.collections)

        let expected = QuickInsertPolicy.maxPinned + QuickInsertPolicy.maxSnippets + QuickInsertPolicy.maxRecent
            + QuickInsertPolicy.maxCollections * QuickInsertPolicy.maxCollectionClips
        #expect(set.entries.count == expected)
        #expect(try QuickInsertEnvelope.seal(set, with: SymmetricKey(size: .bits256)).count < 1024 * 1024)
    }

    @Test("a picture's text is found by the keyboard's search, however many pictures there are")
    func whenSearching_thenPictureTextIsFound() throws {
        let clips = try Clips()
        for index in 0..<40 {
            clips.picture("serial number \(index) invoice")
        }
        clips.picture("Wi-Fi password board room")
        for index in 0..<300 {
            clips.text("filler \(index)")
        }

        let set = try clips.set()
        let menu = KeyboardMenu(hasFullAccess: true) { set }

        #expect(menu.entries(matching: "board room").map(\.recognizedText) == ["Wi-Fi password board room"])
        #expect(menu.entries(matching: "invoice").count == 40)
    }
}

private extension ClipboardItem {
    func also(_ body: (ClipboardItem) -> Void) -> ClipboardItem {
        body(self)
        return self
    }
}
