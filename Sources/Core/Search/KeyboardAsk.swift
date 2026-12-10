// SPDX-License-Identifier: MIT
import Foundation

/// The keyboard's Ask (ADR 0116): one question at a time turned into filters, on the device. A new question replaces
/// the one in flight, and `cancel` (an edit, the page closing, the keyboard hiding, the set going away, a pick) drops
/// it. Only the answer to the question still being asked applies, and it applies once.
@MainActor
public final class KeyboardAsk {
    public enum State: Equatable, Sendable {
        case idle
        case asking(question: String)
    }

    public private(set) var state = State.idle
    private let interpret: @Sendable (String) async -> AskPestoQuery
    /// The generation, not `Task.isCancelled`, decides whether an answer applies: `FallbackQueryInterpreter` turns a
    /// cancelled model into the rules' answer, so a cancelled question still returns one.
    private var generation = 0
    private var task: Task<Void, Never>?

    public init(interpret: @escaping @Sendable (String) async -> AskPestoQuery) {
        self.interpret = interpret
    }

    /// The person's switch, carried by the set, and the device's own answer: the model runs only when both allow it,
    /// and otherwise the rules answer alone.
    public convenience init(asksWithModel: Bool, system: AIAvailability = .system) {
        let interpreter = Self.usesModel(asksWithModel: asksWithModel, system: system)
            ? FallbackQueryInterpreter(primary: OnDeviceQueryInterpreter())
            : FallbackQueryInterpreter(primary: NoModel())
        self.init { await interpreter.interpret($0) }
    }

    public static func usesModel(asksWithModel: Bool, system: AIAvailability) -> Bool {
        asksWithModel && system.isAvailable
    }

    /// Asks `question`, trimmed, and calls `apply` with its answer unless another question or a cancel comes first.
    /// Blank words ask nothing. The task is returned so a caller can wait for it; it is never needed to cancel.
    @discardableResult
    public func ask(_ question: String, apply: @escaping @MainActor (AskPestoQuery) -> Void) -> Task<Void, Never>? {
        let question = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty else { return nil }
        cancel()
        let asked = generation
        state = .asking(question: question)
        let interpret = interpret
        let task = Task { [weak self] in
            let query = await interpret(question)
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

    private struct NoModel: QueryInterpreting {
        func interpret(_: String) async throws -> AskPestoQuery {
            throw AppleIntelligenceClient.ClientError.unavailable
        }
    }
}
