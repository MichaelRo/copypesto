// SPDX-License-Identifier: MIT
import Foundation
import SwiftData
import Testing
@testable import Pesto
@testable import PestoCore

extension HostedGlobals {
    /// Migration Assistant brings a Mac's preferences and files to the new one but not its history key (ADR 0017).
    @Suite("A Mac that lost its history key joins sync as a new one")
    @MainActor
    final class LostKeySyncTests {
        private let marks = SealedHighWaterStore.standardURL
        private let savedID: String = AppDefaults.store.value(for: Setting.deviceID)
        private let savedSync: Bool = AppDefaults.store.value(for: Setting.syncEnabled)

        init() throws {
            AppDefaults.store.set("old-mac", for: Setting.deviceID)
            AppDefaults.store.set(true, for: Setting.syncEnabled)
            try FileManager.default.createDirectory(
                at: marks.deletingLastPathComponent(), withIntermediateDirectories: true
            )
            try Data("sealed under the lost key".utf8).write(to: marks)
        }

        isolated deinit {
            AppDefaults.store.set(savedID, for: Setting.deviceID)
            AppDefaults.store.set(savedSync, for: Setting.syncEnabled)
            try? FileManager.default.removeItem(at: marks)
        }

        @Test("removing the unreadable history leaves the old Mac's place in sync")
        func whenHistoryIsDiscarded_thenSyncStartsFresh() throws {
            let container = try ModelContainerSetup.makeInMemory()

            try AppDelegate().discardUnreadableHistory(in: ModelContext(container))

            let id: String = AppDefaults.store.value(for: Setting.deviceID)
            #expect(!id.isEmpty && id != "old-mac")
            #expect(!AppDefaults.store.value(for: Setting.syncEnabled))
            #expect(!FileManager.default.fileExists(atPath: marks.path))
        }
    }
}
