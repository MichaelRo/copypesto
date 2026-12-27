// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore

@Suite("Asking for the sync key, and what a refusal says", .serialized)
@MainActor
final class SyncApproverTests {
    private let folder = FileManager.default.temporaryDirectory
        .appendingPathComponent("pesto-sync-approver-\(UUID().uuidString)")
    private let time = TimeBox()

    deinit {
        try? FileManager.default.removeItem(at: folder)
    }

    private func join(_ mac: SyncMac, key: String) async {
        await mac.controller.turnOn()
        await mac.controller.useRecoveryKey(key)
        mac.controller.confirmJoin()
        await mac.controller.syncNow()
    }

    @Test("with several devices the person picks one, and only that one shows the request")
    func whenSeveralDevicesCanApprove_thenTheChosenOneIsAsked() async throws {
        let a = try SyncMac(name: "mac-a", folder: folder, time: time)
        await a.controller.turnOn()
        guard case let .recoveryKey(key) = a.controller.flow else {
            Issue.record("no recovery key, got \(a.controller.flow)")
            return
        }
        a.controller.cancelFlow()
        await a.controller.syncNow()
        let b = try SyncMac(name: "mac-b", folder: folder, time: time)
        await join(b, key: key)
        let c = try SyncMac(name: "mac-c", folder: folder, time: time)
        await c.controller.turnOn()

        c.controller.askAnotherMac()
        guard case let .chooseApprover(devices) = c.controller.flow else {
            Issue.record("expected a choice, got \(c.controller.flow)")
            return
        }
        #expect(devices.map(\.id) == ["mac-a", "mac-b"])

        c.controller.askForKey(from: "mac-b")
        guard case let .pairing(words, approver) = c.controller.flow else {
            Issue.record("expected the words, got \(c.controller.flow)")
            return
        }
        #expect(approver == "mac-b\u{2019}s Mac")
        a.controller.refresh()
        b.controller.refresh()
        #expect(a.controller.pendingJoin == nil)
        #expect(b.controller.pendingJoin?.words == words)
        a.controller.pause()
        b.controller.pause()
    }

    @Test("devices that share a name are told apart, and an identity in another device's folder is not listed")
    func whenNamesRepeat_thenTheListTellsThemApart() async throws {
        let a = try SyncMac(name: "mac-a", folder: folder, time: time)
        await a.controller.turnOn()
        let layout = SyncFolderLayout(root: folder)
        let mine = try #require(SyncController.publicIdentities(layout).first)
        try FileManager.default.createDirectory(at: layout.device("planted"), withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: layout.identity("mac-a"), to: layout.identity("planted"))

        #expect(SyncController.publicIdentities(layout).map(\.deviceID) == ["mac-a"])
        #expect(SyncApprover.list([mine]).map(\.name) == ["mac-a\u{2019}s Mac"])
        #expect(SyncApprover.list([mine, mine]).first?.name == "mac-a\u{2019}s Mac (AC-A)")
        a.controller.pause()
    }

    @Test("a mistyped recovery key says so in words", arguments: ["not a key", "", "AAAA-BBBB-CCCC"])
    func whenTheRecoveryKeyIsMistyped_thenTheSentenceSaysToCheckIt(typed: String) async throws {
        let a = try SyncMac(name: "mac-a", folder: folder, time: time)
        await a.controller.turnOn()
        let b = try SyncMac(name: "mac-b", folder: folder, time: time)
        await b.controller.turnOn()

        await b.controller.useRecoveryKey(typed)

        #expect(b.controller.flow == .failed(SyncCopy.wrongRecoveryKey))
        a.controller.pause()
    }

    @Test("no sync error reaches a person as code")
    func whenDescribed_thenNoTextNamesASwiftError() {
        let errors: [SyncError] = [
            .clockFarAhead, .malformed("key"), .wrongKey, .badSignature, .unknownSigner, .wrongVault, .wrongEpoch,
            .rollback, .fork, .brokenChain, .unsupportedVersion, .downgradeRefused, .deviceUnknown, .vaultWentBack,
            .otherGroup
        ]
        for error in errors {
            let text = SyncController.describe(error)
            #expect(!text.contains("SyncError") && !text.contains("error "), "\(error): \(text)")
        }
    }

    @Test("clips another device cleared are reported, so the next backup is not refused as much smaller")
    func whenAPeerClears_thenTheRemovedClipsAreCounted() async throws {
        let a = try SyncMac(name: "mac-a", folder: folder, time: time)
        await a.controller.turnOn()
        guard case let .recoveryKey(key) = a.controller.flow else {
            Issue.record("no recovery key, got \(a.controller.flow)")
            return
        }
        a.controller.cancelFlow()
        for text in ["one", "two", "three"] {
            time.advance(by: 1)
            try await a.site.copy(text)
        }
        await a.controller.syncNow()
        let b = try SyncMac(name: "mac-b", folder: folder, time: time)
        var removals: [SyncRemoval] = []
        b.controller.onClipsRemoved = { removals.append($0) }
        await join(b, key: key)
        #expect(try b.clips().count == 3)

        time.advance(by: 1)
        try await a.storage.clearNonPinned(in: .all, clearsSyncedDevices: true)
        await a.controller.syncNow()
        await b.controller.syncNow()

        #expect(try b.clips().isEmpty)
        #expect(removals.map(\.clips).reduce(0, +) == 3 && removals.last?.remaining == 0)
        a.controller.pause()
        b.controller.pause()
    }
}
