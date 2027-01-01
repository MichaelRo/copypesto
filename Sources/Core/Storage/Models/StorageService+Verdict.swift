// SPDX-License-Identifier: MIT
import Foundation
import SwiftData

extension StorageService {
    /// A clip whose verdict was not saved stays covered, so a store that refuses once (a full disk, a busy file) is
    /// asked again. A task of its own, which holds neither an analysis slot nor the picture while it waits: other clips
    /// are judged meanwhile.
    func retryVerdict(of itemID: UUID, input: IngestAnalysisInput, analysis: IngestAnalysis) {
        let input = input.withoutImage
        var kept = analysis
        kept.predecodedBoundedPNG = nil
        let verdict = kept
        let delays = verdictSaving.retryDelays
        let taskID = UUID()
        // Detached: the model executor runs a task of the actor's own inline, so it could end before it is tracked.
        let task = Task.detached(priority: .utility) { [self] in
            var isSaved = false
            for delay in delays where !isSaved && !Task.isCancelled {
                try? await Task.sleep(for: delay)
                guard !Task.isCancelled else { break }
                isSaved = await finishAnalysis(of: itemID, input: input, analysis: verdict)
            }
            await endRetry(taskID, for: itemID, owesVerdict: !isSaved && !Task.isCancelled)
        }
        trackBackgroundTask(taskID, for: itemID, in: &pendingAnalyses, task: task)
    }

    private func endRetry(_ taskID: UUID, for itemID: UUID, owesVerdict: Bool) {
        if owesVerdict { verdictSaving.isOwed = true }
        endAnalysis(taskID, for: itemID)
    }

    /// Clips left pending by an app that quit mid-judging are judged again, from their stored data.
    public func resumePendingAnalysis() async {
        judgeClipsLeftPending()
    }

    /// Also runs after a copy is saved while a verdict is owed: that save shows the store takes changes again. A clip
    /// that is being judged now is left alone, since a second verdict could undo what the person chose after the first.
    func judgeClipsLeftPending() {
        let pending: [ClipboardItem]
        do {
            pending = try modelContext
                .fetch(FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.analysisPending }))
            verdictSaving.isOwed = false
        } catch {
            verdictSaving.isOwed = true
            Self.analysisLogger.error("Pending clips not read: \(error.localizedDescription, privacy: .public)")
            return
        }
        for item in pending where pendingItemTasks[item.id] == nil {
            guard let data = item.blob?.decryptedData() else {
                item.analysisPending = false
                continue
            }
            let isImage = item.type == .image
            let text = isImage ? "" : String(bytes: data, encoding: .utf8) ?? ""
            startAnalysis(
                of: item.id,
                input: input(
                    for: item.type, image: isImage ? data : nil, text: text, link: nil, contentHash: item.contentHash
                )
            )
        }
        try? saveOrRollback()
    }

    /// A verdict can come after a newer copy, which the last-item file then already describes.
    func mirrorLateVerdict(of item: ClipboardItem) {
        let copied = item.timestamp
        let newer = FetchDescriptor<ClipboardItem>(predicate: #Predicate {
            $0.timestamp > copied && !$0.analysisPending && $0.sensitivityRaw == nil
        })
        guard ((try? modelContext.fetchCount(newer)) ?? 0) > 0 else {
            mirrorToLastItemFile(item)
            return
        }
        if keepsOutOfLastItemFile(item) { lastItemStore.clear(ifItemID: item.id) }
    }
}
