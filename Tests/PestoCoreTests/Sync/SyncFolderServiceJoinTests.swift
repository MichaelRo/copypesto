// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore

@Suite("Sync folder service: a sync asked for as a pass ends", .serialized, .timeLimit(.minutes(1)))
@MainActor
struct SyncFolderServiceJoinTests {
    let layout = SyncFolderLayout(
        root: FileManager.default.temporaryDirectory.appendingPathComponent("pesto-sync-join-\(UUID().uuidString)")
    )
    let time = TimeBox()

    @Test("a sync asked for after a pass's last step but before its caller resumes still makes a pass of its own")
    func whenAskedAsAPassEnds_thenItStillRuns() async throws {
        defer { try? FileManager.default.removeItem(at: layout.root) }
        let a = try SyncSite(name: "mac-a", layout: layout, time: time)
        let b = try SyncSite(name: "mac-b", layout: layout, time: time)
        let made = try SyncGroupManager.create(
            layout: layout,
            identity: a.identity,
            keyStore: a.keyStore,
            now: time.now
        )
        try b.keyStore.saveSyncKey(made.group.key, vaultID: made.group.vault.vaultID, epoch: 1)
        try await a.copy("arrived while b was locked")
        time.advance()
        await a.service.syncNow()

        b.lockedFlag.value = true
        var late: Task<Void, Never>?
        b.service.onStatusChange = { status in
            guard status == .paused, late == nil else { return }
            // The pass has nothing left to await: this runs before the first caller is resumed.
            b.lockedFlag.value = false
            late = Task { await b.service.syncNow() }
        }
        await b.service.syncNow()
        await late?.value

        #expect(try b.texts() == ["arrived while b was locked"])
    }
}
