// SPDX-License-Identifier: MIT
import Foundation
import PestoCore
import SwiftData

extension AppState {
    func cancelAIWork(clearLoading: Bool = true) {
        aiRunGeneration &+= 1
        aiPartGeneration &+= 1
        aiTask?.cancel()
        aiTask = nil
        aiPartTask?.cancel()
        aiPartTask = nil
        if clearLoading {
            if aiIsLoading {
                aiIsLoading = false
            }
            if aiResult != nil {
                aiResult = nil
            }
        }
    }

    func shouldRecordSearchQuery(_ query: String) -> Bool {
        guard !isHistoryLocked else { return false }
        if let programmatic = programmaticSearchText, query == programmatic { return false }
        return true
    }

    /// Describes an image with the on-device model. Needs no key and sends nothing off this Mac.
    func runImageDescription(_ imageData: Data) {
        cancelAIWork(clearLoading: false)
        let generation = aiRunGeneration
        aiIsLoading = true
        aiTask = Task { [weak self] in
            guard let self else { return }
            let result = await aiCoordinator.describeImage(imageData)
            guard generation == aiRunGeneration else { return }
            aiTask = nil
            guard !Task.isCancelled, !isHistoryLocked else {
                aiIsLoading = false
                return
            }
            publish(result)
            aiIsLoading = false
        }
    }

    /// Renders a bounded thumbnail for `itemID` and describes it inside the tracked AI task so History Lock or a
    /// newer action cancels thumbnail decoding cleanly.
    func runImageDescription(itemID: UUID, container: ModelContainer) {
        cancelAIWork(clearLoading: false)
        let generation = aiRunGeneration
        aiIsLoading = true
        aiTask = Task { [weak self] in
            guard let self else { return }
            let service = await ThumbnailServices.shared.service(for: container)
            let image = await service.thumbnail(for: itemID, maxPixel: 1024)
            guard generation == aiRunGeneration else { return }
            guard !Task.isCancelled, !isHistoryLocked else {
                aiTask = nil
                aiIsLoading = false
                return
            }
            guard let image else {
                aiTask = nil
                publish(AIResult(
                    action: .describeImage,
                    sourcePreview: "Image",
                    result: String(localized: "That picture couldn\u{2019}t be read."),
                    isError: true
                ))
                aiIsLoading = false
                return
            }
            let result = await aiCoordinator.describeImage(image.data)
            guard generation == aiRunGeneration else { return }
            aiTask = nil
            guard !Task.isCancelled, !isHistoryLocked else {
                aiIsLoading = false
                return
            }
            publish(result)
            aiIsLoading = false
        }
    }

    /// Runs an AI action on the given text with the on-device model.
    /// Result is published via `aiResult`; errors, including "Apple Intelligence is off", surface as `isError`.
    func runAIAction(
        _ action: AIAction, text: String, totalCharacters: Int? = nil, isProtected: Bool = false,
        sourceItemID: UUID? = nil, fullLength: Int? = nil
    ) {
        cancelAIWork(clearLoading: false)
        let generation = aiRunGeneration
        aiIsLoading = true
        aiTask = Task { [weak self] in
            guard let self else { return }
            if let parts = aiCoordinator.parts(
                action: action, text: text, totalCharacters: totalCharacters, fullLength: fullLength
            ) {
                await startPartsRun(
                    action: action, text: text, parts: parts, isProtected: isProtected,
                    sourceItemID: sourceItemID, generation: generation
                )
                if generation == aiRunGeneration { aiTask = nil }
                return
            }
            let result = await aiCoordinator.run(action: action, text: text, totalCharacters: totalCharacters)
                .protecting(isProtected).madeFrom(sourceItemID)
            guard generation == aiRunGeneration else { return }
            aiTask = nil
            guard !Task.isCancelled, !isHistoryLocked else {
                aiIsLoading = false
                return
            }
            publish(result)
            aiIsLoading = false
        }
    }

    /// The first part of a long summary is read at once, as a short text is; the rest wait for the person
    /// (`docs/design/ai-chunked-summary.md`). A failure of the first part is shown as any failure is.
    func startPartsRun(
        action: AIAction, text: String, parts: AIParts, isProtected: Bool,
        sourceItemID: UUID?, generation: UInt64? = nil
    ) async {
        let activeGeneration = generation ?? aiRunGeneration
        var run = AIRun(action: action, parts: parts)
        let preview = String(text.prefix(80)).replacingOccurrences(of: "\n", with: " ")
        guard let first = run.next else {
            if activeGeneration == aiRunGeneration { aiIsLoading = false }
            return
        }
        switch await aiCoordinator.summarizePart(action: action, part: first) {
        case let .answer(answer):
            guard activeGeneration == aiRunGeneration else { return }
            guard !Task.isCancelled, !isHistoryLocked else {
                aiIsLoading = false
                return
            }
            run.record(answer)
            aiRun = run
            publish(AIResult(
                action: action, sourcePreview: preview, result: run.text, isProtected: isProtected,
                sourceItemID: sourceItemID, progress: run.progress(isReading: false, isCombining: false, failure: nil)
            ))
        case let .failure(message):
            guard activeGeneration == aiRunGeneration else { return }
            guard !Task.isCancelled, !isHistoryLocked else {
                aiIsLoading = false
                return
            }
            aiResult = AIResult(action: action, sourcePreview: preview, result: message, isError: true)
        }
        if activeGeneration == aiRunGeneration { aiIsLoading = false }
    }

    /// One model call for the next part, when the person asks for it. Cancel keeps the parts already read.
    func readNextAIPart() {
        guard let run = aiRun, let part = run.next, let current = aiResult, aiPartTask == nil else { return }
        aiPartGeneration &+= 1
        let partGeneration = aiPartGeneration
        publish(current.with(
            result: run.text, progress: run.progress(isReading: true, isCombining: false, failure: nil)
        ))
        aiPartTask = Task { [weak self, aiCoordinator] in
            let outcome = await aiCoordinator.summarizePart(action: run.action, part: part)
            self?.finishPart(outcome, generation: partGeneration)
        }
    }

    func combineAIParts() {
        guard let run = aiRun, run.isComplete, run.combined == nil, let current = aiResult, aiPartTask == nil else {
            return
        }
        aiPartGeneration &+= 1
        let partGeneration = aiPartGeneration
        publish(current.with(
            result: run.text, progress: run.progress(isReading: false, isCombining: true, failure: nil)
        ))
        aiPartTask = Task { [weak self, aiCoordinator] in
            let outcome = await aiCoordinator.combine(action: run.action, answers: run.answersForCombining)
            guard let self, partGeneration == aiPartGeneration, !Task.isCancelled, !isHistoryLocked,
                  var latest = aiRun, let latestResult = aiResult else { return }
            aiPartTask = nil
            switch outcome {
            case let .answer(summary):
                latest.combined = summary
                aiRun = latest
                publish(latestResult.with(
                    result: latest.text, progress: latest.progress(isReading: false, isCombining: false, failure: nil)
                ))
            case let .failure(message):
                publish(latestResult.with(
                    result: latest.text, progress: latest.progress(
                        isReading: false,
                        isCombining: false,
                        failure: message
                    )
                ))
            }
        }
    }

    func cancelAIPart() {
        aiPartGeneration &+= 1
        aiPartTask?.cancel()
        aiPartTask = nil
        guard let run = aiRun, let current = aiResult else { return }
        publish(current.with(
            result: run.text, progress: run.progress(isReading: false, isCombining: false, failure: nil)
        ))
    }

    private func finishPart(_ outcome: AIActionCoordinator.PartOutcome, generation: UInt64) {
        guard generation == aiPartGeneration, !Task.isCancelled, !isHistoryLocked,
              var run = aiRun, let current = aiResult else { return }
        aiPartTask = nil
        switch outcome {
        case let .answer(answer):
            run.record(answer)
            aiRun = run
            publish(current.with(
                result: run.text, progress: run.progress(isReading: false, isCombining: false, failure: nil)
            ))
        case let .failure(message):
            publish(current.with(
                result: run.text, progress: run.progress(isReading: false, isCombining: false, failure: message)
            ))
        }
    }

    private func publish(_ result: AIResult) {
        aiResult = result
        AIResultAnnouncement.announce(result)
    }
}
