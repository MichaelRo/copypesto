// SPDX-License-Identifier: MIT
import Foundation
import Synchronization

/// What Make Question calls a question (ADR 0120): the on-device model's name for the blank when it answers, else the
/// kind of value selected (a date, an email…), else a plain name; always one the text does not already ask, so two
/// questions never merge. The selected words are the question's default, never its name.
public enum QuestionNaming {
    private static let contextLength = 400
    private static let maxWords = 4

    /// How long Make Question waits for the model, so it stays one write.
    public static let limit = Duration.seconds(2)

    /// The model's name for a question made from `selection`, or nil when it fails, answers with nothing usable or is
    /// slower than `limit`.
    public static func name(
        in text: String, selection: NSRange, using complete: @escaping SnippetNaming.Completion,
        limit: Duration = limit
    ) async
    -> String? {
        let ask = request(in: text, selection: selection)
        // Not a task group: a group waits for every child before it returns, so a model call that ignores cancellation
        // would hold Make Question for as long as it ran. The first of the answer and the limit resumes; the other is
        // cancelled and ignored.
        let answer = Mutex<CheckedContinuation<String?, Never>?>(nil)
        let finish: @Sendable (String?) -> Void = { name in
            answer.withLock { waiting in
                waiting?.resume(returning: name)
                waiting = nil
            }
        }
        var racers: [Task<Void, Never>] = []
        let name = await withCheckedContinuation { continuation in
            answer.withLock { $0 = continuation }
            racers = [
                Task { await finish((try? complete(ask.system, ask.message)).flatMap(Self.name(fromAnswer:))) },
                Task {
                    try? await Task.sleep(for: limit)
                    finish(nil)
                }
            ]
        }
        racers.forEach { $0.cancel() }
        return name
    }

    public static func request(in text: String, selection: NSRange) -> SnippetNaming.Request {
        let ns = text as NSString
        let start = max(0, selection.location - contextLength)
        let end = min(ns.length, NSMaxRange(selection) + contextLength)
        let before = ns.substring(with: NSRange(location: start, length: selection.location - start))
        let after = ns.substring(with: NSRange(location: NSMaxRange(selection), length: end - NSMaxRange(selection)))
        let selected = ns.substring(with: selection)
        var message = "Text:\n\(before)[blank]\(after)"
        if !selected.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            message += "\n\nThe blank now says: \(selected)"
        }
        return SnippetNaming.Request(
            system: "You name the blank of a reusable text template: what a person is asked to type there. "
                + "Reply with the name only, 1 to 3 words, no explanation.",
            message: message
        )
    }

    public static func name(fromAnswer answer: String) -> String? {
        let line = answer.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        let name = line
            .replacingOccurrences(of: #"^\s*\d+[.)]\s*"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "\"'“”‘’.:").union(.whitespaces))
        guard !name.isEmpty, name.count <= FillInParser.maxLabelLength,
              name.split(separator: " ").count <= maxWords,
              !name.contains(where: { "{}\"|=".contains($0) }) else { return nil }
        return name
    }

    public static func kindName(for selected: String) -> String? {
        let value = selected.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }
        if value.wholeMatch(of: /[$€£¥₹]\s?\d[\d.,]*|\d[\d.,]*\s?[$€£¥₹]/) != nil { return "amount" }
        if value.wholeMatch(of: /[+-]?\d+([.,]\d+)*/) != nil { return "number" }
        guard let detected = wholeMatch(in: value) else { return nil }
        switch detected.resultType {
        case .date: return "date"
        case .phoneNumber: return "phone"
        case .link: return detected.url?.scheme == "mailto" ? "email" : "link"
        default: return nil
        }
    }

    public static func unique(_ name: String, among taken: [String]) -> String {
        let used = Set(taken.map { $0.lowercased() })
        guard used.contains(name.lowercased()) else { return name }
        var number = 2
        while used.contains("\(name) \(number)".lowercased()) {
            number += 1
        }
        return "\(name) \(number)"
    }

    private static func wholeMatch(in value: String) -> NSTextCheckingResult? {
        let types: NSTextCheckingResult.CheckingType = [.date, .phoneNumber, .link]
        guard let detector = try? NSDataDetector(types: types.rawValue) else { return nil }
        let whole = NSRange(location: 0, length: (value as NSString).length)
        return detector.firstMatch(in: value, range: whole).flatMap { $0.range == whole ? $0 : nil }
    }
}
