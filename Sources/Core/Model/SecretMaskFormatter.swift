// SPDX-License-Identifier: MIT
import Foundation

/// Parsed Swiss Vault display model for all 9 secret categories (C11).
/// Operates strictly on already-masked preview strings (`sensitivityMaskedPreview`) and `SensitivityCategory` —
/// never reads plaintext and never discloses exact length for passwords, credentials, SSNs, or marked secrets.
public struct SecretMaskDisplay: Equatable, Sendable {
    public let symbolName: String
    public let eyebrowLabel: String
    public let leadAccent: String?
    public let maskBody: String
    public let tailAccent: String?
    public let compactMask: String?
    public let isPEMBlock: Bool
    public let subline: String?

    public init(
        symbolName: String,
        eyebrowLabel: String,
        leadAccent: String? = nil,
        maskBody: String,
        tailAccent: String? = nil,
        compactMask: String? = nil,
        isPEMBlock: Bool = false,
        subline: String? = nil
    ) {
        self.symbolName = symbolName
        self.eyebrowLabel = eyebrowLabel
        self.leadAccent = leadAccent
        self.maskBody = maskBody
        self.tailAccent = tailAccent
        self.compactMask = compactMask
        self.isPEMBlock = isPEMBlock
        self.subline = subline
    }
}

/// Shared monospaced secret-mask formatting and kind-aware icon selection for Mac and iOS cards (C11).
/// Operates strictly on already-masked preview strings (`sensitivityMaskedPreview`) — never reads plaintext.
public enum SecretMaskFormatter {
    private static let dots4 = String(repeating: "\u{2022}", count: 4)
    private static let dots8 = String(repeating: "\u{2022}", count: 8)
    private static let dots12 = String(repeating: "\u{2022}", count: 12)
    private static let dotsGrouped12 = "\(dots4) \(dots4) \(dots4)"
    private static let dotsGrouped16 = "\(dots4) \(dots4) \(dots4) \(dots4)"

    /// Compact card-number mask preserving only the last four digits when a card column is narrow (`•••• 4242`).
    public static func shortCardMask(_ mask: String) -> String {
        let beforeParen = mask.split(separator: "(", maxSplits: 1).first.map(String.init) ?? mask
        let digits = beforeParen.filter(\.isNumber)
        let suffix = digits.suffix(4)
        return suffix.isEmpty ? dots4 : "\(dots4) \(suffix)"
    }

    /// Kind-aware SF Symbol for a masked secret card (all verified on macOS & iOS).
    public static func symbolName(for category: SensitivityCategory?) -> String {
        switch category {
        case .creditCard: "creditcard"
        case .apiKey, .oauthToken: "key.fill"
        case .privateKey: "key.horizontal.fill"
        case .jwt: "curlybraces"
        case .ssn: "person.text.rectangle"
        case .credential: "clock.badge.checkmark"
        case .password, .markedSecret, nil: "lock.fill"
        }
    }

    /// Transforms an already-masked preview string into a serene Swiss Vault card specimen.
    public static func parse(category: SensitivityCategory?, maskedPreview: String) -> SecretMaskDisplay {
        let symbol = symbolName(for: category)
        let label = category?.badgeLabel ?? String(localized: "Secret")
        let countLine = extractHiddenCount(from: maskedPreview).map {
            String(localized: "\($0) characters hidden")
        }

        switch category {
        case .creditCard:
            return parseCreditCard(symbol: symbol, label: label, maskedPreview: maskedPreview)
        case .oauthToken:
            let vendor = extractVendorPrefixAndLabel(from: maskedPreview)
            return SecretMaskDisplay(
                symbolName: symbol,
                eyebrowLabel: vendor.label ?? label,
                leadAccent: vendor.prefix,
                maskBody: vendor.prefix != nil ? dots12 : dotsGrouped16,
                subline: countLine
            )
        case .apiKey:
            return SecretMaskDisplay(
                symbolName: symbol, eyebrowLabel: label, maskBody: dotsGrouped16, subline: countLine
            )
        case .jwt:
            let d3 = String(repeating: "\u{2022}", count: 3)
            let d6 = String(repeating: "\u{2022}", count: 6)
            return SecretMaskDisplay(
                symbolName: symbol, eyebrowLabel: label, leadAccent: "eyJ",
                maskBody: "\(d3).\(d6).\(dots4)", subline: countLine
            )
        case .privateKey:
            return SecretMaskDisplay(
                symbolName: symbol, eyebrowLabel: label, maskBody: dotsGrouped12, isPEMBlock: true, subline: countLine
            )
        case .ssn:
            let ssnMask = "\(String(repeating: "\u{2022}", count: 3)) \u{2013} "
                + "\(String(repeating: "\u{2022}", count: 2)) \u{2013} \(dots4)"
            return SecretMaskDisplay(symbolName: symbol, eyebrowLabel: label, maskBody: ssnMask)
        case .credential:
            return SecretMaskDisplay(
                symbolName: symbol, eyebrowLabel: label, maskBody: dots12,
                subline: String(localized: "Temporary")
            )
        case .password:
            return SecretMaskDisplay(symbolName: symbol, eyebrowLabel: label, maskBody: dots12)
        case .markedSecret, nil:
            return SecretMaskDisplay(symbolName: symbol, eyebrowLabel: label, maskBody: dots8)
        }
    }

    private static func parseCreditCard(symbol: String, label: String, maskedPreview: String) -> SecretMaskDisplay {
        let beforeParen = maskedPreview.split(separator: "(", maxSplits: 1).first.map(String.init) ?? maskedPreview
        let digits = beforeParen.filter(\.isNumber)
        let last4 = digits.count >= 4 ? String(digits.suffix(4)) : nil
        let lead = beforeParen.trimmingCharacters(in: .whitespacesAndNewlines)
        let bodyWithoutTail = if let last4, lead.hasSuffix(last4) {
            String(lead.dropLast(last4.count))
        } else {
            "\(dotsGrouped12) "
        }
        return SecretMaskDisplay(
            symbolName: symbol,
            eyebrowLabel: label,
            maskBody: bodyWithoutTail,
            tailAccent: last4,
            compactMask: last4.map { "\(dots4) \($0)" }
        )
    }

    private static func extractVendorPrefixAndLabel(from raw: String) -> (prefix: String?, label: String?) {
        var prefix: String?
        if let dotsRange = raw.range(of: dots4) {
            let candidate = String(raw[..<dotsRange.lowerBound]).trimmingCharacters(in: .whitespaces)
            if !candidate.isEmpty, candidate.count <= 16, !candidate.contains(" ") {
                prefix = candidate
            }
        }
        var label: String?
        if let open = raw.firstIndex(of: "("), let close = raw.lastIndex(of: ")"), open < close {
            let inside = raw[raw.index(after: open)..<close]
            if let comma = inside.firstIndex(of: ",") {
                let candidate = String(inside[..<comma]).trimmingCharacters(in: .whitespaces)
                if !candidate.isEmpty, candidate.count <= 32 {
                    label = candidate
                }
            }
        }
        return (prefix, label)
    }

    private static func extractHiddenCount(from raw: String) -> Int? {
        guard let open = raw.firstIndex(of: "("), let close = raw.lastIndex(of: ")"), open < close else {
            return nil
        }
        let chars = Array(raw[raw.index(after: open)..<close])
        var runs: [String] = []
        var current = ""
        for idx in chars.indices {
            let ch = chars[idx]
            if ch.isNumber {
                current.append(ch)
            } else if !current.isEmpty, isGroupingSeparator(ch),
                      idx + 1 < chars.count, chars[idx + 1].isNumber
            {
                continue
            } else if !current.isEmpty {
                runs.append(current)
                current = ""
            }
        }
        if !current.isEmpty { runs.append(current) }
        guard let last = runs.last, let value = Int(last), value > 0 else { return nil }
        return value
    }

    private static func isGroupingSeparator(_ ch: Character) -> Bool {
        ch == "," || ch == "." || ch == " " || ch == "\u{00A0}" || ch == "\u{202F}" || ch == "'"
    }
}
