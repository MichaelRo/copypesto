// SPDX-License-Identifier: MIT
import Foundation
import Observation

/// Scene-owned fallback for `LibraryCommands` so iPad hardware-keyboard shortcuts (`⌘,`, `⌘N`, `⌘1–9`, `⌘F`, `⌘I`)
/// stay wired immediately at launch before the detail column gains explicit focus.
@MainActor
@Observable
final class LibraryCommandRouter {
    var listActions: ListCommandActions?
    @ObservationIgnored var ownerToken: UUID?

    func register(_ actions: ListCommandActions, owner: UUID) {
        ownerToken = owner
        listActions = actions
    }

    func unregister(owner: UUID) {
        if ownerToken == owner {
            ownerToken = nil
            listActions = nil
        }
    }
}
