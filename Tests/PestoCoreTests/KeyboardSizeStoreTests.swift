// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore

@Suite("KeyboardSize and its shared group store")
struct KeyboardSizeStoreTests {
    @Test("the sizes are Small, System and Large, in that order, with their labels")
    func whenListed_thenSmallSystemLarge() {
        #expect(KeyboardSize.allCases == [.small, .system, .large])
        #expect(KeyboardSize.small.shortLabel == "S")
        #expect(KeyboardSize.system.shortLabel == "Auto")
        #expect(KeyboardSize.large.shortLabel == "L")
        #expect(KeyboardSize.small.displayName == "Small")
        #expect(KeyboardSize.system.displayName == "System")
        #expect(KeyboardSize.large.displayName == "Large")
    }

    @Test("a Medium chosen before Medium was dropped reads as System, from a setting or a saved record")
    func whenMediumWasStored_thenItReadsAsSystem() throws {
        #expect(KeyboardSize(rawValue: "medium") == .system)
        #expect(KeyboardSize(rawValue: "huge") == nil)

        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("keyboard-size-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let store = KeyboardSizeStore(root: dir)
        try Data(#"{"size":"medium","updatedAt":0}"#.utf8).write(to: store.url)
        #expect(store.load()?.size == .system)
    }

    @Test("KeyboardSizeStore returns nil when missing or corrupt")
    func whenMissingOrCorrupt_thenLoadReturnsNil() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("keyboard-size-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = KeyboardSizeStore(root: dir)
        #expect(store.load() == nil)

        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: store.url)
        #expect(store.load() == nil)
    }

    @Test("KeyboardSizeStore saves and loads records and overwrites older values")
    func whenSaved_thenLoadReturnsLatestRecord() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("keyboard-size-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = KeyboardSizeStore(root: dir)
        let firstDate = Date(timeIntervalSince1970: 1_800_000_000)
        try store.save(.large, at: firstDate)

        let first = try #require(store.load())
        #expect(first == KeyboardSizeStore.Record(size: .large, updatedAt: firstDate))

        let secondDate = Date(timeIntervalSince1970: 1_800_000_120)
        try store.save(.small, at: secondDate)

        let second = try #require(store.load())
        #expect(second == KeyboardSizeStore.Record(size: .small, updatedAt: secondDate))

        let mortar = WidgetSnapshot.Theme(
            lightGround: "#EFECE7", darkGround: "#1D1B18", lightAccent: "#7A553A", darkAccent: "#C89D7C"
        )
        try store.saveTheme(mortar, at: Date(timeIntervalSince1970: 1_800_000_999))
        let themed = try #require(store.load())
        #expect(themed.size == .small)
        #expect(themed.updatedAt == secondDate)
        #expect(themed.theme == mortar)

        let thirdDate = Date(timeIntervalSince1970: 1_800_001_500)
        try store.save(.large, at: thirdDate)
        let preserved = try #require(store.load())
        #expect(preserved.size == .large)
        #expect(preserved.updatedAt == thirdDate)
        #expect(preserved.theme == mortar)
    }
}
