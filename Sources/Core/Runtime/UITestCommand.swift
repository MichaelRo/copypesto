// SPDX-License-Identifier: MIT
import Foundation

/// Commands a UI test sends to a running `-UITestMode` app in place of the global hotkeys, which are
/// never registered under test. Shared by the app and the UI-test runner.
public enum UITestCommand: String, CaseIterable, Sendable {
    case showOverlay
    case checkShelfVisibility
    /// Writes `menu bar icon is on screen` or `menu bar icon is left out` to the command log, so a test that needs the
    /// status item can tell a crowded menu bar (macOS leaves the icon out) from a missing one.
    case checkMenuBarIcon
    case hideOverlay
    case showQuickMenu
    case togglePinnedWindow
    case openSettings
    case openSettingsAtData
    case showOnboarding
    case openAbout
    case deleteFocusedClip
    case lockHistory
    case toggleHideContents
    /// Shows the toast and keeps it up (it fades after 2.5 s otherwise), so the accessibility audit can measure it.
    case showToast
    /// Switches the running UI-test app between dark and light appearance so audits can test both in one launch.
    case setAppearanceDark
    case setAppearanceLight
    /// Moves the focus along the shelf to its last clip in steps, so every card in between is drawn once; writes
    /// `walk-done` into the work directory when it arrives (`scripts/check-memory-budget.sh`).
    case walkShelfToEnd
    /// The person's own ⌘V while a paste stack runs; the global key monitor is not installed under test.
    case stackUserPaste
    /// Benchmark drivers (`scripts/bench-shelf.sh`): the shelf moves its focus as arrow keys do, timing each step to
    /// the
    /// frame it appears in, and writes `bench-done` when it has finished.
    case benchArrowSteps
    case benchArrowHold
    case benchCycleCollections
    /// ⌘] held down: 40 switches at key-repeat pace.
    case benchCycleHold
    /// Cycles the collections 4 rounds with `PESTO_AB_FLAGS` off, then on, alternately, marking each with a `variant`
    /// event.
    case benchCycleAB
    case setAccessibilityTrusted
    case setAccessibilityDenied
}

/// A directory-backed queue between the runner and the app. The runner is sandboxed and cannot post
/// distributed notifications, but it shares the working directory with the app, so commands travel as files.
public enum UITestCommandQueue {
    public static let directoryName = "commands"

    public static func enqueue(_ command: UITestCommand, in directory: URL) throws {
        let queue = directory.appendingPathComponent(directoryName, isDirectory: true)
        try FileManager.default.createDirectory(at: queue, withIntermediateDirectories: true)
        // Zero-padded monotonic clock so a lexical sort is the enqueue order across both processes.
        let stamp = String(format: "%020llu", DispatchTime.now().uptimeNanoseconds)
        let file = queue.appendingPathComponent("\(stamp)-\(UUID().uuidString).cmd")
        try Data(command.rawValue.utf8).write(to: file, options: .atomic)
    }

    public static func drain(in directory: URL) -> [UITestCommand] {
        let queue = directory.appendingPathComponent(directoryName, isDirectory: true)
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: queue.path) else { return [] }
        var commands: [UITestCommand] = []
        for name in names.filter({ $0.hasSuffix(".cmd") }).sorted() {
            let file = queue.appendingPathComponent(name)
            if let data = try? Data(contentsOf: file),
               let raw = String(data: data, encoding: .utf8),
               let command = UITestCommand(rawValue: raw)
            {
                commands.append(command)
            }
            try? FileManager.default.removeItem(at: file)
        }
        return commands
    }
}

public struct UITestBenchRequest: Equatable, Sendable {
    public enum Kind: Sendable { case arrowSteps, arrowHold, cycleCollections, cycleHold, cycleAB }
    public let kind: Kind
    public let serial = UUID()

    public init(kind: Kind) {
        self.kind = kind
    }

    public init?(_ command: UITestCommand) {
        switch command {
        case .benchArrowSteps: self.init(kind: .arrowSteps)
        case .benchArrowHold: self.init(kind: .arrowHold)
        case .benchCycleCollections: self.init(kind: .cycleCollections)
        case .benchCycleHold: self.init(kind: .cycleHold)
        case .benchCycleAB: self.init(kind: .cycleAB)
        default: return nil
        }
    }
}
