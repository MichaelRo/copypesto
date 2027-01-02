// SPDX-License-Identifier: MIT
import Foundation
import PestoCore

/// What VoiceOver says about a clip card. The label is stable ("link from Safari: the text") because automation and
/// tests find cards by it; everything else a sighted person can see on the card goes in the value.
struct CardAccessibility {
    let type: ClipboardType
    let sourceName: String?
    /// Already masked for secrets and already turned into a file description for file clips.
    let preview: String
    let isHiddenSensitive: Bool
    let isPinned: Bool
    let hotkeySlot: Int?
    let burnsAfterPaste: Bool
    let expiresAt: Date?
    let tags: [String]
    let collectionName: String?
    let isRemote: Bool
    let age: TimeInterval
    /// Its place among the picked clips, or nil when it is not picked.
    let pickNumber: Int?
    /// The name the person gave the clip, if any.
    var title: String?
    /// A link's own page title, beside the person's (ADR 0015).
    var pageTitle: String?
    /// Set for a clip masked as a secret: VoiceOver says what kind it is, and the mask without the dots.
    var secretCategory: SensitivityCategory?
    /// "marked red", for a clip the person marked (ADR 0015).
    var mark: String?

    var label: String {
        let source = sourceName.map { " from \($0)" } ?? ""
        if isHiddenSensitive { return "\(typeName)\(source): sensitive content, hidden" }
        if let secretCategory {
            return "\(typeName)\(source): \(Self.categoryName(secretCategory)), \(Self.spokenMask(preview))"
        }
        let text = CardPreviewText.spokenExcerpt(preview, maxCharacters: 120)
        return text.isEmpty ? "\(typeName)\(source)" : "\(typeName)\(source): \(text)"
    }

    /// A mask drawn as dots is read one dot at a time; it is "hidden" instead, and what the mask keeps (the last four
    /// digits, a key's prefix, "45 characters hidden") is still said.
    static func spokenMask(_ mask: String) -> String {
        var words: [String] = []
        var currentWord = ""
        var pendingDotRun = false
        for char in mask {
            if char == "•" {
                if !currentWord.isEmpty {
                    words.append(currentWord)
                    currentWord.removeAll(keepingCapacity: true)
                }
                pendingDotRun = true
            } else if char.isWhitespace {
                if !currentWord.isEmpty {
                    words.append(currentWord)
                    currentWord.removeAll(keepingCapacity: true)
                }
            } else {
                if pendingDotRun {
                    words.append("hidden")
                    pendingDotRun = false
                }
                currentWord.append(char)
            }
        }
        if !currentWord.isEmpty { words.append(currentWord) }
        if pendingDotRun { words.append("hidden") }
        return words.isEmpty ? "hidden" : words.joined(separator: " ")
    }

    static func categoryName(_ category: SensitivityCategory) -> String {
        switch category {
        case .creditCard: "card number"
        case .ssn: "social security number"
        case .jwt: "token"
        case .apiKey: "API key"
        case .oauthToken: "access token"
        case .privateKey: "private key"
        case .password: "password"
        case .credential: "credential"
        case .markedSecret: "secret"
        }
    }

    static func spokenPick(_ number: Int) -> String {
        "selected, number \(number)"
    }

    var value: String {
        var parts: [String] = []
        if let title = title?.trimmingCharacters(in: .whitespaces), !title.isEmpty { parts.append("named \(title)") }
        if let page = pageTitle?.trimmingCharacters(in: .whitespaces), !page.isEmpty { parts.append("page \(page)") }
        if let mark { parts.append(mark) }
        if isPinned { parts.append("pinned") }
        if let hotkeySlot { parts.append("control \(hotkeySlot)") }
        if burnsAfterPaste { parts.append("burns after paste") }
        if let expiresAt, !burnsAfterPaste {
            parts.append("expires \(expiresAt.formatted(date: .abbreviated, time: .shortened))")
        }
        if !tags.isEmpty { parts.append(String(localized: "tags \(tags.count) \(Self.list(tags))")) }
        if let collectionName { parts.append("in \(collectionName)") }
        if isRemote { parts.append("from another device") }
        parts.append(Self.spokenAge(age))
        if let pickNumber { parts.append(Self.spokenPick(pickNumber)) }
        return parts.joined(separator: ", ")
    }

    static func spokenAge(_ seconds: TimeInterval) -> String {
        CardAge.spoken(interval: seconds)
    }

    private var typeName: String {
        switch type {
        case .url: "link"
        case .color: "color"
        default: type.rawValue
        }
    }

    private static func list(_ items: [String]) -> String {
        guard items.count > 1, let last = items.last else { return items.joined() }
        return items.dropLast().joined(separator: ", ") + " and " + last
    }
}
