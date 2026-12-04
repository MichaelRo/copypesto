// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation
import Testing
@testable import PestoCore

@Suite("What the keyboard saved stays in it until Pesto has the clip (ADR 0104)")
struct KeyboardAdditionsTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func text(_ value: String, at seconds: TimeInterval = 0, file: String = UUID().uuidString)
    -> KeyboardAddition? {
        KeyboardAddition.text(value, isRemote: false, date: now.addingTimeInterval(seconds), inboxFile: file)
    }

    private func picture(at seconds: TimeInterval = 0, bytes: Int = 1000, file: String = UUID().uuidString)
    -> KeyboardAddition? {
        KeyboardAddition.picture(
            thumbnail: Data(repeating: 7, count: bytes), isRemote: false, date: now.addingTimeInterval(seconds),
            inboxFile: file
        )
    }

    @Test("an added clip goes first, and the oldest go once there are too many or their pictures weigh too much")
    func whenClipsAreAdded_thenNewestFirstWithinBounds() throws {
        var additions = KeyboardAdditions()
        for index in 0..<(KeyboardAdditions.maxItems + 3) {
            additions = try additions.adding(#require(text("copy \(index)", at: TimeInterval(index))))
        }
        #expect(additions.items.count == KeyboardAdditions.maxItems)
        #expect(additions.items.first?.entry.text == "copy \(KeyboardAdditions.maxItems + 2)")

        var heavy = KeyboardAdditions()
        let perPicture = QuickInsertPolicy.maxThumbnailBytes
        let fits = KeyboardAdditions.maxThumbnailBytes / perPicture
        for index in 0..<(fits + 2) {
            heavy = try heavy.adding(#require(picture(at: TimeInterval(index), bytes: perPicture)))
        }
        #expect(heavy.items.count == fits)
        #expect(heavy.items.reduce(0) { $0 + ($1.entry.thumbnail?.count ?? 0) } <= KeyboardAdditions.maxThumbnailBytes)
    }

    @Test("a clip stays while its inbox file waits or while it is newer than the set; once Pesto has it, it goes")
    func whenPestoHasTheClip_thenItLeavesTheAdditions() throws {
        let waiting = try #require(text("still in the inbox", at: -60, file: "a"))
        let drained = try #require(text("drained and in the set", at: -60, file: "b"))
        let newer = try #require(text("saved after the set", at: 10, file: "c"))
        let additions = KeyboardAdditions(items: [newer, drained, waiting])
        let kept = additions.current(pendingInboxFiles: ["a"], setCreatedAt: now)
        #expect(kept.items.map(\.inboxFile) == ["c", "a"])
        #expect(additions.current(pendingInboxFiles: [], setCreatedAt: nil).items.count == 3)
    }

    @Test("a secret, a blank copy and a picture with no thumbnail are never added")
    func whenACopyMayNotBeShown_thenNoAddition() {
        #expect(text("4111 1111 1111 1111") == nil)
        #expect(text("  \n") == nil)
        #expect(text(String(repeating: "a", count: QuickInsertPolicy.maxEntryBytes + 1)) == nil)
        #expect(picture(bytes: 0) == nil)
        #expect(picture(bytes: QuickInsertPolicy.maxThumbnailBytes + 1) == nil)
    }

    @Test("additions show first among the recent clips, a picture too, never a text the set has, never when locked")
    func whenShown_thenAdditionsLeadTheRecentClips() throws {
        let pinned = QuickInsertEntry(
            id: UUID(), section: .pinned, kind: .text, title: "Home", text: "12 Basil Lane", expandsOnInsert: false,
            date: now.addingTimeInterval(-3600)
        )
        let recent = QuickInsertEntry(
            id: UUID(), section: .recent, kind: .text, title: "lunch", text: "lunch at noon", expandsOnInsert: false,
            date: now.addingTimeInterval(-60)
        )
        let set = QuickInsertSet(createdAt: now.addingTimeInterval(-60), entries: [pinned, recent])
        let shot = try #require(picture(at: 5))
        let link = try #require(text("https://example.com/menu", at: 2))
        let duplicate = try #require(text("lunch at noon", at: 3))
        let shown = set.showing([link, shot, duplicate])
        #expect(shown.entries.map(\.kind) == [.image, .url, .text, .text])
        #expect(shown.entries.first?.thumbnail?.count == 1000)
        #expect(shown.entries.count(where: { $0.text == "lunch at noon" }) == 1)
        #expect(QuickInsertSet.locked().showing([link, shot]).entries.isEmpty)
        let remote = try #require(KeyboardAddition.text("from the Mac", isRemote: true, date: now, inboxFile: "r"))
        #expect(remote.entry.fromAnotherDevice)
        #expect(!remote.entry.sourceIsThisDevice)
        #expect(remote.entry.section == .recent)
    }

    @Test("the file opens only with the key derived for it: the set's own key opens neither it nor the set from it")
    func whenSealed_thenOnlyTheDerivedKeyOpensIt() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("additions-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let setKey = SymmetricKey(size: .bits256)
        let file = KeyboardAdditionsFile(root: root)
        let additions = try KeyboardAdditions(items: [#require(text("saved"))])

        try file.write(additions, setKey: setKey)
        #expect(try file.read(setKey: setKey) == additions)
        #expect(KeyboardAdditionsFile.key(from: setKey) != setKey)
        #expect(throws: (any Error).self) {
            try SealedGroupFile(root: root, format: .keyboardAdditions).read(KeyboardAdditions.self, with: setKey)
        }
        #expect(throws: (any Error).self) {
            try SealedGroupFile(root: root, format: .quickInsert).read(QuickInsertSet.self, with: setKey)
        }
        #expect(throws: (any Error).self) { try file.read(setKey: SymmetricKey(size: .bits256)) }
        file.remove()
        #expect(try file.read(setKey: setKey) == KeyboardAdditions())
    }
}
