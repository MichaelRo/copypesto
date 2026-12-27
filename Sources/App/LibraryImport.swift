// SPDX-License-Identifier: MIT
import os
import PestoCore
import SwiftData
import SwiftUI

/// The import of another app's library, from the person's yes to the line that says what came of it. It belongs to the
/// app and not to the Settings page, so leaving the page neither stops it nor loses its result.
@MainActor
@Observable
final class LibraryImport {
    struct Progress: Equatable {
        var done: Int
        let total: Int
    }

    private(set) var progress: Progress?
    private(set) var isStopping = false
    private(set) var message: String?
    /// What each app's import brought in during this session; not remembered, because a newer library can be imported
    /// tomorrow and a stored flag would then be wrong.
    private(set) var importedThisSession: [ImportSource: Int] = [:]
    @ObservationIgnored private var stopRequest = OSAllocatedUnfairLock(initialState: false)
    @ObservationIgnored private var task: Task<Void, Never>?
    private let logger = Logger(subsystem: AppIdentity.logSubsystem, category: "LibraryImport")

    var isRunning: Bool {
        progress != nil
    }

    @discardableResult
    func start(
        _ preview: ImportPreview, includingHistory: Bool, into container: ModelContainer, undoHistory: UndoHistory?
    )
    -> Task<Void, Never>? {
        guard !isRunning else {
            Task { await preview.source.discard() }
            return nil
        }
        message = nil
        isStopping = false
        progress = Progress(done: 0, total: preview.importCount(includingHistory: includingHistory))
        stopRequest = OSAllocatedUnfairLock(initialState: false)
        let running = Task {
            message = await run(preview, includingHistory, container, undoHistory)
            progress = nil
            isStopping = false
        }
        task = running
        return running
    }

    /// Ends the import after the clip in hand. What came in stays, as one Undo when it is small enough for that.
    func stop() {
        guard isRunning else { return }
        isStopping = true
        stopRequest.withLock { $0 = true }
    }

    /// For a wipe of the history: nothing may come in after it.
    func stopAndWait() async {
        guard isRunning else { return }
        stop()
        await task?.value
    }

    func clearMessage() {
        message = nil
    }

    private func run(
        _ preview: ImportPreview, _ includingHistory: Bool, _ container: ModelContainer, _ undoHistory: UndoHistory?
    ) async
    -> String {
        let stopRequest = stopRequest
        do {
            let summary = try await PasteMigrator(modelContainer: container).migrate(
                plan: preview.plan, from: preview.source, includingHistory: includingHistory,
                exclusionRules: ExclusionRules.fromSettings(), undoHistory: undoHistory
            ) { [weak self] done, total in
                await MainActor.run { self?.progress = Progress(done: done, total: total) }
            } isStopRequested: {
                stopRequest.withLock { $0 }
            }
            count(summary.imported, from: preview.appName)
            let report = ImportReport(summary: summary, plan: preview.plan, includingHistory: includingHistory)
            return Self.message(for: report, appName: preview.appName)
        } catch let interrupted as PasteMigrator.Interrupted {
            count(interrupted.summary.imported, from: preview.appName)
            if !isStopping { log(interrupted.cause) }
            return Self.message(forInterrupted: interrupted.summary, wasStopped: isStopping)
        } catch {
            guard !isStopping else { return String(localized: "Stopped. Nothing came in.") }
            log(error)
            return String(localized: "Couldn\u{2019}t import from that library. Try again.")
        }
    }

    private func count(_ imported: Int, from appName: String) {
        guard imported > 0, let source = ImportSource.allCases.first(where: { $0.name == appName }) else { return }
        importedThisSession[source, default: 0] += imported
    }

    private func log(_ error: any Error) {
        let cause = error as NSError
        logger.error("Import stopped: \(cause.domain, privacy: .public) \(cause.code, privacy: .public)")
    }

    static func message(for report: ImportReport, appName: String) -> String {
        var parts = [
            report.imported == 0
                ? String(localized: "Nothing new.") : String(localized: "\(report.imported) clips imported.")
        ]
        if !report.isUndoable, report.imported > 0 {
            parts.append(String(localized: "Undo is not available for an import this large."))
        }
        if report.alreadyHere > 0 {
            parts.append(String(localized: "\(report.alreadyHere) were already in Pesto."))
        }
        if report.stayed > 0 {
            parts.append(String(localized: "\(report.stayed) stayed in \(appName)."))
        }
        if report.leftOut > 0 {
            parts.append(String(localized: "\(report.leftOut) could not come in."))
        }
        return parts.joined(separator: " ")
    }

    static func message(forInterrupted summary: PasteMigrator.Summary, wasStopped: Bool) -> String {
        let start = wasStopped ? String(localized: "Stopped.") : String(localized: "Couldn\u{2019}t finish importing.")
        let rest = summary.isUndoable
            ? String(localized: "\(summary.imported) clips came in, and Undo takes them back.")
            : String(localized: "\(summary.imported) clips came in and stay in Pesto.")
        return start + " " + rest
    }
}
