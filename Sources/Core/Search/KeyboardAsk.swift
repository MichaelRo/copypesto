// SPDX-License-Identifier: MIT
import Foundation
import Observation

/// The keyboard's Ask (ADR 0116): one question at a time turned into filters, on the device. A new question replaces
/// the one in flight, and `cancel` (an edit, the page closing, the keyboard hiding, the set going away, a pick) drops
/// it. Only the answer to the question still being asked applies, and it applies once.
@MainActor
@Observable
public final class KeyboardAsk {
    public enum State: Equatable, Sendable {
        case idle
        case asking(question: String)
    }

    /// Turns a question into filters, with the on-device model or with the rules alone.
    public typealias Interpret = @Sendable (_ question: String, _ usesModel: Bool) async -> AskPestoQuery

    public private(set) var state = State.idle
    @ObservationIgnored private let interpret: Interpret
    @ObservationIgnored private let availability: @MainActor () -> AIAvailability
    /// The generation, not `Task.isCancelled`, decides whether an answer applies: `FallbackQueryInterpreter` turns a
    /// cancelled model into the rules' answer, so a cancelled question still returns one.
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var task: Task<Void, Never>?

    /// `availability` is the device's own answer, read at each question because the model can finish downloading
    /// while the keyboard is open.
    public init(
        interpret: @escaping Interpret = KeyboardAsk.onDevice,
        availability: @escaping @MainActor () -> AIAvailability = { .system }
    ) {
        self.availability = availability
        self.interpret = interpret
    }

    public var isAsking: Bool {
        state != .idle
    }

    /// The model runs only when Pesto's switch, carried by the set, and the device both allow it; otherwise the rules
    /// answer alone.
    public static func usesModel(asksWithModel: Bool, system: AIAvailability) -> Bool {
        asksWithModel && system.isAvailable
    }

    /// Asks `question`, trimmed, and calls `apply` with its answer unless another question or a cancel comes first.
    /// Blank words ask nothing. The task is returned so a caller can wait for it; it is never needed to cancel.
    @discardableResult
    public func ask(
        _ question: String, asksWithModel: Bool, apply: @escaping @MainActor (AskPestoQuery) -> Void
    )
    -> Task<Void, Never>? {
        let question = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty else { return nil }
        cancel()
        let asked = generation
        let usesModel = Self.usesModel(asksWithModel: asksWithModel, system: availability())
        state = .asking(question: question)
        let interpret = interpret
        let task = Task { [weak self] in
            let query = await interpret(question, usesModel)
            guard let self, generation == asked else { return }
            state = .idle
            self.task = nil
            apply(query)
        }
        self.task = task
        return task
    }

    public func cancel() {
        task?.cancel()
        task = nil
        generation &+= 1
        state = .idle
    }

    public static let onDevice: Interpret = { question, usesModel in
        let interpreter = usesModel
            ? FallbackQueryInterpreter(primary: OnDeviceQueryInterpreter())
            : FallbackQueryInterpreter(primary: NoModel())
        return await interpreter.interpret(question)
    }

    private struct NoModel: QueryInterpreting {
        func interpret(_: String) async throws -> AskPestoQuery {
            throw AppleIntelligenceClient.ClientError.unavailable
        }
    }
}
