// SPDX-License-Identifier: MIT
import Foundation
import PestoCore
import SwiftData
import Testing
@testable import Pesto

@MainActor
struct LockedHistory {
    let state: AppState
    let container: ModelContainer
    let board: Pinboard
    let clipID: UUID

    func boards() throws -> [Pinboard] {
        try ModelContext(container).fetch(FetchDescriptor<Pinboard>())
    }

    func clip() throws -> ClipboardItem? {
        try ModelContext(container).fetch(FetchDescriptor<ClipboardItem>()).first
    }

    static func make(in state: AppState = AppState()) async throws -> LockedHistory {
        let container = try ModelContainerSetup.makeInMemory()
        let service = StorageService(modelContainer: container, environment: .testing())
        try await service.ingest(PasteboardCapture(
            typeIdentifier: "public.utf8-plain-text", payload: Data("a".utf8), payloadString: "a",
            timestamp: .now, contentHash: "hash-a"
        ))
        let board = Pinboard(name: "Work", symbolName: "folder", colorHex: "#112233", sortOrder: 0)
        container.mainContext.insert(board)
        try container.mainContext.save()
        state.storageService = service
        state.historyContainer = container
        AppDefaults.store.set(true, for: Setting.biometricLockEnabled)
        state.checkAndApplyBiometricLock()
        let clipID = try #require(container.mainContext.fetch(FetchDescriptor<ClipboardItem>()).first).id
        return LockedHistory(state: state, container: container, board: board, clipID: clipID)
    }
}
