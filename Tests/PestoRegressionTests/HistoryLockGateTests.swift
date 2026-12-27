// SPDX-License-Identifier: MIT
import Foundation
import Testing

/// Every way in to the history (Shortcuts, AppleScript, `pesto://`) must ask whether the history is locked first.
@Suite("History lock gates")
struct HistoryLockGateTests {
    private func text(_ relative: String) throws -> String {
        try String(contentsOf: SourceTree.sources.appendingPathComponent(relative), encoding: .utf8)
    }

    @Test("an intent or AppleScript command that reads the store also checks the lock")
    func storeReadersCheckTheLock() throws {
        let files = try SourceTree.swiftFiles(in: "Features/Intents", minimum: 3)
            + SourceTree.swiftFiles(in: "App/AppleScript", minimum: 3)
        var offenders: [String] = []
        for file in files {
            let source = try String(contentsOf: file, encoding: .utf8)
            let touchesHistory = source.contains("modelContainer") || source.contains("historyContainer")
                || source.contains("pasteItem")
            let isPlumbing = file.lastPathComponent == "ScriptingContext.swift"
            let checksLock = source.contains("historyIsAccessible") || source.contains("isHistoryLockedNow")
            if touchesHistory, !isPlumbing, !checksLock { offenders.append(file.lastPathComponent) }
        }

        #expect(offenders.isEmpty, "these read history without checking the lock: \(offenders)")
    }

    @Test("a view changes or reads clips through the service that is nil while the history is locked")
    func viewsUseTheUnlockedService() throws {
        let harmless = ["undoHistory", "learnedRules", "learnedRulePeek", "upgradePendingGIFIfNeeded"]
        let asksForItself = ["DataSettings.swift", "DataSettings+PasteImport.swift", "SnippetsView.swift"]
        var offenders: [String] = []
        for file in try SourceTree.swiftFiles(in: "Features", minimum: 50)
            where !asksForItself.contains(file.lastPathComponent)
        {
            let source = try String(contentsOf: file, encoding: .utf8)
            for use in source.components(separatedBy: "appState.storageService").dropFirst()
                where !harmless.contains(where: { use.hasPrefix("?.\($0)") })
            {
                offenders.append("\(file.lastPathComponent): \(use.prefix(40))")
            }
        }
        for name in asksForItself {
            let file = try #require(try SourceTree.swiftFiles(in: "Features", minimum: 50)
                .first { $0.lastPathComponent == name })
            let source = try String(contentsOf: file, encoding: .utf8)
            #expect(source.contains("ProtectedAction.permitted") || source.contains("isHistoryLockedNow"), "\(name)")
        }

        #expect(offenders.isEmpty, "use appState.unlockedStorage: \(offenders)")
    }

    @Test("an app file that carries out a person's change to clips or collections checks the lock")
    func personsChangesCheckTheLock() throws {
        let changes = [
            "deleteCollection(id:", "togglePinned(", "setPinned(", "assignHotkeySlot(", "assignFreeHotkeySlot(",
            "addSnippet(", "clearNonPinned(in: range", "HistoryExporter("
        ]
        let checks = ["isHistoryLockedNow", "unlockedStorage", "ProtectedAction.permitted"]
        var offenders: [String] = []
        for file in try SourceTree.swiftFiles(in: "App", minimum: 50) + SourceTree.swiftFiles(in: "Mobile", minimum: 50)
            where !["AppDelegate+UITest.swift", "MobileSeed.swift"].contains(file.lastPathComponent)
        {
            let source = try String(contentsOf: file, encoding: .utf8)
                .replacingOccurrences(of: "appState.setPinned(", with: "")
            for body in source.components(separatedBy: "func ").dropFirst()
                where changes.contains(where: body.contains) && !checks.contains(where: body.contains)
            {
                offenders.append("\(file.lastPathComponent): \(body.prefix(40))")
            }
        }

        #expect(offenders.isEmpty, "these change the history without checking the lock: \(offenders)")
    }

    @Test("a question left on screen asks again before it clears, and settings that delete clips ask for the unlock")
    func slowAnswersAskAgain() throws {
        let clear = try text("App/AppDelegate+ClearHistory.swift")
        let afterQuestion = try #require(clear.components(separatedBy: "confirmClear(count: count, range: range)")
            .dropFirst().first)
        #expect(afterQuestion.prefix(120).contains("ProtectedAction.permitted"))

        let general = try text("Features/Settings/GeneralSettings.swift")
        for setting in ["retentionDays", "retentionMaxItems", "clearOnScreenLock", "clearOnQuit"] {
            #expect(general.contains("$\(setting).afterUnlock(appState)"), "\(setting)")
            #expect(!general.contains("$\(setting))"), "\(setting)")
        }
        #expect(try text("Features/Settings/SetupChoiceRow.swift").contains("$retentionDays.afterUnlock(appState)"))
        #expect(try text("Features/Settings/SettingsPanes.swift")
            .contains("HistoryLockGate { LearnedRulesSettings() }"))
    }

    @Test("a file panel or an import preview can stay open past the lock, so what follows it asks again")
    func whatFollowsAPanelAsksAgain() throws {
        for (file, panel) in [
            ("Features/Settings/BackupSettings.swift", "Choose the folder for the backup file"),
            ("Features/Settings/SyncRows.swift", "SyncFolderPanel.choose("),
            ("Features/Settings/SyncSheets.swift", "SyncFolderPanel.choose(")
        ] {
            let after = try #require(text(file).components(separatedBy: panel).dropFirst().first)
            #expect(after.prefix(300).contains("ProtectedAction.permitted"), "\(file)")
        }
        for (file, function) in [
            ("Features/Settings/DataSettings+PasteImport.swift", "func importPlanned("),
            ("Features/Settings/DataSettings.swift", "func runPasteImport("),
            ("Features/Settings/BackupSheets.swift", "private func restore(_ preview"),
            ("Features/Settings/BackupSheets.swift", "private func restoreSettingsOnly("),
            ("Features/Settings/BackupSheets.swift", "private func applyHeldBack(")
        ] {
            let body = try #require(text(file).components(separatedBy: function).dropFirst().first)
            let asks = body.prefix(700).contains("ProtectedAction.permitted") || body.prefix(300).contains("permits()")
            #expect(asks, "\(function)")
        }
        let setUp = try text("Features/Settings/AutoBackupSettingsView.swift")
        #expect(setUp.contains("guard let folder, await appState.unlockHistoryIfNeeded()"))
        #expect(setUp.contains("if locked, recoveryKey != nil { onClose() }"))
    }

    @Test("the command bar is covered over a locked history wherever it is shown")
    func everyCommandBarIsCovered() throws {
        var hosts = 0
        for file in try SourceTree.swiftFiles(in: "Features", minimum: 50) {
            let source = try String(contentsOf: file, encoding: .utf8)
            for use in source.components(separatedBy: "CommandBarView(").dropFirst()
                where use.hasPrefix(")") || use.hasPrefix("host:")
            {
                hosts += 1
                #expect(
                    use.prefix(120).contains(".commandBarLocked(appState.isHistoryLocked)"),
                    "\(file.lastPathComponent)"
                )
            }
        }
        #expect(hosts >= 2)
    }

    @Test("nothing puts a clip into Spotlight (ADR 0002)")
    func nothingIndexesClips() throws {
        for file in try SourceTree.everySwiftFile() where file.lastPathComponent != "SpotlightCleanup.swift" {
            let source = try String(contentsOf: file, encoding: .utf8)
            #expect(!source.contains("indexSearchableItems"), "\(file.lastPathComponent) indexes into Spotlight")
        }
    }
}
