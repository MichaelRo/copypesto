// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore

/// The folder, clock and helpers the pairing-code suites share.
@MainActor
protocol PairingCodeSuite {
    var folder: URL { get }
    var time: TimeBox { get }
}

extension PairingCodeSuite {
    var layout: SyncFolderLayout {
        SyncFolderLayout(root: folder)
    }

    func groupAndNewcomer(_ names: String...) async throws -> [SyncMac] {
        let a = try SyncMac(name: "mac-a", folder: folder, time: time)
        await a.controller.turnOn()
        time.advance()
        await a.controller.syncNow()
        var macs = [a]
        for name in names {
            let mac = try SyncMac(name: name, folder: folder, time: time)
            await mac.controller.turnOn()
            #expect(mac.controller.flow == .needsKey)
            macs.append(mac)
        }
        return macs
    }

    func payload(_ mac: SyncMac) throws -> String {
        guard case let .showingCode(payload, _) = mac.controller.flow else {
            throw ExpectedFlow(flow: mac.controller.flow)
        }
        return payload
    }

    func hasKey(_ mac: SyncMac) throws -> Bool {
        if case .ready = try SyncGroupManager.open(layout: layout, keyStore: mac.keyStore, preferring: nil) {
            return true
        }
        return false
    }

    /// Looks for up to two seconds, so a join that happens is never missed under load; a test that expects no join
    /// also checks what is on disk or on screen, which a slow look cannot fake.
    func joined(_ mac: SyncMac) async throws -> Bool {
        for _ in 0..<40 {
            mac.controller.refresh()
            if try hasKey(mac) { return true }
            try await Task.sleep(for: .milliseconds(50))
        }
        return false
    }
}

struct ExpectedFlow: Error {
    let flow: SyncFlow
}
