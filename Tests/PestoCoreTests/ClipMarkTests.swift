// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation
import SwiftData
import Testing
@testable import PestoCore

@Suite("A clip's color mark")
struct ClipMarkTests {
    @Test("the ten marks keep their stored names and their order")
    func storedNamesAreStable() {
        #expect(ClipMark.allCases.map(\.rawValue) == [
            "red", "orange", "yellow", "green", "blue", "purple", "pink", "teal", "brown", "graphite"
        ])
        let unknown = ClipMark.allCases.filter { !$0.isKnown }
        #expect(unknown.isEmpty)
    }

    @Test("a mark a later version adds is kept as it is, not dropped, and is not one this version shows")
    func whenMarkIsUnknown_thenKeptButNotShown() throws {
        let json = Data(#"{"tags":[],"customTitle":"Kept","mark":"ultraviolet"}"#.utf8)

        let metadata = try JSONDecoder().decode(ItemMetadata.self, from: json)

        #expect(metadata.customTitle == "Kept")
        #expect(metadata.mark?.rawValue == "ultraviolet")
        #expect(metadata.mark?.isKnown == false)
        let again = try JSONDecoder().decode(ItemMetadata.self, from: JSONEncoder().encode(metadata))
        #expect(again.mark?.rawValue == "ultraviolet")
    }

    @Test("a record that carries teal decodes as a known mark and round-trips unchanged")
    func whenMarkIsTeal_thenKnownAndUnchanged() throws {
        let json = Data(#"{"tags":[],"mark":"teal"}"#.utf8)

        let metadata = try JSONDecoder().decode(ItemMetadata.self, from: json)

        #expect(metadata.mark == .teal)
        #expect(metadata.mark?.isKnown == true)
        let again = try JSONDecoder().decode(ItemMetadata.self, from: JSONEncoder().encode(metadata))
        #expect(again == metadata)
        #expect(again.mark?.rawValue == "teal")
    }

    @Test("a mark is metadata: it makes the metadata non-empty and round-trips")
    func markRoundTrips() throws {
        let metadata = ItemMetadata(mark: .blue)

        #expect(!metadata.isEmpty)
        #expect(try JSONDecoder().decode(ItemMetadata.self, from: JSONEncoder().encode(metadata)) == metadata)
    }

    @MainActor
    @Test("an unmarked clip keeps the sync fingerprint it had before marks existed, so nothing is sent again")
    func whenUnmarked_thenFingerprintUnchanged() throws {
        let context = try ModelContext(ModelContainerSetup.makeInMemory())
        let item = ClipboardItem(
            type: .text, previewText: "", contentHash: "h", byteSize: 1, deviceID: "d", sequenceNumber: 1
        )
        context.insert(item)
        item.customTitle = "T"
        let metadata = item.metadata
        let before: [String] = [
            item.id.uuidString, item.contentHash, item.typeRaw, String(item.analysisPending), item.sensitivityRaw ?? "",
            String(item.isNSFW), String(item.isPinned), "", "", metadata.customTitle ?? "", metadata.userNote ?? "",
            metadata.tags.joined(separator: "\u{1F}"), metadata.customSymbolName ?? "", ""
        ]
        let fingerprintBeforeMarks = Data(SHA256.hash(data: Data(before.joined(separator: "\u{1E}").utf8))).hexString

        #expect(item.syncFingerprintValue() == fingerprintBeforeMarks)

        item.mark = .red
        #expect(item.syncFingerprintValue() != fingerprintBeforeMarks)
    }

    @Test("every offered mark has a name, and an unknown one has none")
    func whenAMarkIsNamed_thenOnlyKnownOnesHaveNames() {
        #expect(ClipMark.allCases.compactMap(\.name) == [
            "Red", "Orange", "Yellow", "Green", "Blue", "Purple", "Pink", "Teal", "Brown", "Graphite"
        ])
        #expect(ClipMark(rawValue: "ultraviolet").name == nil)
    }

    @Test("choosing a color marks every clip with it, unless every clip already has it, which takes it off")
    func whenAColorIsChosenForSeveralClips_thenItIsRemovedOnlyWhenAllHaveIt() {
        #expect(ClipMark.choosing(.red, over: [.red, nil]) == .red)
        #expect(ClipMark.choosing(.red, over: [.red, .blue]) == .red)
        #expect(ClipMark.choosing(.red, over: [nil]) == .red)
        #expect(ClipMark.choosing(.red, over: [.red]) == nil)
        #expect(ClipMark.choosing(.red, over: [.red, .red]) == nil)
        #expect(ClipMark.choosing(.red, over: []) == .red)
    }
}
