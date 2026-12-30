// SPDX-License-Identifier: MIT
import Foundation

/// Non-secret smart entity card specimens (C10):
/// - 4 instant zero-cost linear specimens parsed directly on display: Email, Tracking, Phone, Coordinates.
/// - 2 ingest-cached specimens stored inside encrypted `ItemMetadata`: Event Date (Mini Calendar Tile) & Street
/// Address.
/// Gate 0: NEVER runs on secrets (`sensitivityRaw != nil`) and NEVER magnifies 6-digit OTP codes.
public enum EntityCardSpecimen: Codable, Equatable, Sendable {
    case email(local: String, domain: String)
    case tracking(carrier: String, grouped: String, lastFour: String)
    case phone(prefix: String?, body: String)
    case coordinates(latitude: String, longitude: String)
    case eventDate(monthShort: String, dayNumber: String, weekdayShort: String?, timeText: String?, title: String)
    case address(street: String, locality: String?)

    public var symbolName: String {
        switch self {
        case .email: "envelope"
        case .tracking: "shippingbox"
        case .phone: "phone"
        case .coordinates: "location"
        case .eventDate: "calendar"
        case .address: "mappin.and.ellipse"
        }
    }

    /// Instant deterministic linear parser for standalone non-secret single-entity clips (Email, Tracking, Phone,
    /// Coordinates). Zero `NSDataDetector`, strictly O(n) on trimmed `≤ 120` character previews.
    public static func parseInstant(_ raw: String) -> EntityCardSpecimen? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 120, !trimmed.contains(where: \.isNewline) else { return nil }
        if let email = parseStandaloneEmail(trimmed) { return email }
        if let tracking = parseStandaloneTracking(trimmed) { return tracking }
        if let coords = parseStandaloneCoordinates(trimmed) { return coords }
        if let phone = parseStandalonePhone(trimmed) { return phone }
        return nil
    }

    // MARK: - Standalone Email

    private static func parseStandaloneEmail(_ text: String) -> EntityCardSpecimen? {
        guard !text.contains(where: \.isWhitespace) else { return nil }
        let parts = text.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2 else { return nil }
        let local = String(parts[0])
        let domain = String(parts[1])
        guard !local.isEmpty, local.count <= 64, domain.count >= 3, domain.contains("."),
              !domain.hasPrefix("."), !domain.hasSuffix(".") else { return nil }
        let validLocal = local.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "._%+-".contains($0)) }
        let validDomain = domain.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || ".-".contains($0)) }
        guard validLocal, validDomain, let tld = domain.split(separator: ".").last,
              tld.count >= 2, tld.allSatisfy(\.isLetter) else { return nil }
        return .email(local: local, domain: domain.lowercased())
    }

    // MARK: - Standalone Tracking Number (UPS 1Z & USPS 22-digit 9[1-5] with check digit)

    private static func parseStandaloneTracking(_ text: String) -> EntityCardSpecimen? {
        let compact = text.uppercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
        guard compact.count >= 18, compact.count <= 26 else { return nil }
        // Only treat as standalone if the entire text is just the tracking number (optionally with spaces/dashes).
        guard text.allSatisfy({ $0.isLetter || $0.isNumber || $0 == " " || $0 == "-" }) else { return nil }

        if compact.count == 18, compact.hasPrefix("1Z"), isValidUPS(compact) {
            return makeTracking(carrier: "UPS", compact: compact)
        }
        if compact.count == 22, compact.allSatisfy(\.isNumber),
           compact.first == "9",
           let second = compact.dropFirst().first, ("1"..."5").contains(second),
           isValidUSPS(compact)
        {
            return makeTracking(carrier: "USPS", compact: compact)
        }
        return nil
    }

    private static func makeTracking(carrier: String, compact: String) -> EntityCardSpecimen {
        let lastFour = String(compact.suffix(4))
        let lead = String(compact.dropLast(4))
        var groups: [String] = []
        var idx = lead.startIndex
        while idx < lead.endIndex {
            let next = lead.index(idx, offsetBy: 4, limitedBy: lead.endIndex) ?? lead.endIndex
            groups.append(String(lead[idx..<next]))
            idx = next
        }
        return .tracking(carrier: carrier, grouped: groups.joined(separator: " "), lastFour: lastFour)
    }

    private static func isValidUPS(_ value: String) -> Bool {
        let bytes = Array(value.utf8)
        guard bytes.count == 18, bytes[0] == 0x31, bytes[1] == 0x5A,
              bytes[17] >= 0x30, bytes[17] <= 0x39 else { return false }
        var oddSum = 0
        var evenSum = 0
        for position in 0..<15 {
            let b = bytes[position + 2]
            let digit: Int
            if b >= 0x30, b <= 0x39 {
                digit = Int(b - 0x30)
            } else if b >= 0x41, b <= 0x5A {
                digit = (Int(b - 0x41) + 2) % 10
            } else {
                return false
            }
            if position.isMultiple(of: 2) { oddSum += digit } else { evenSum += digit }
        }
        let expected = (10 - ((oddSum + evenSum * 2) % 10)) % 10
        return expected == Int(bytes[17] - 0x30)
    }

    private static func isValidUSPS(_ value: String) -> Bool {
        let digits = value.utf8.map { Int($0) - 0x30 }
        guard digits.count == 22, digits.allSatisfy({ (0...9).contains($0) }) else { return false }
        var sum = 0
        for (index, digit) in digits.dropLast().reversed().enumerated() {
            sum += digit * (index.isMultiple(of: 2) ? 3 : 1)
        }
        return ((10 - (sum % 10)) % 10) == digits.last
    }

    // MARK: - Standalone Coordinates (`37.7749, -122.4194`)

    private static func parseStandaloneCoordinates(_ text: String) -> EntityCardSpecimen? {
        let parts = text.split(separator: ",", omittingEmptySubsequences: false)
        guard parts.count == 2 else { return nil }
        let latText = parts[0].trimmingCharacters(in: .whitespaces)
        let lonText = parts[1].trimmingCharacters(in: .whitespaces)
        guard latText.contains("."), lonText.contains("."),
              let lat = Double(latText), let lon = Double(lonText),
              (-90...90).contains(lat), (-180...180).contains(lon),
              !(lat == 0 && lon == 0) else { return nil }
        let latDir = lat >= 0 ? "N" : "S"
        let lonDir = lon >= 0 ? "E" : "W"
        let latFormatted = String(format: "%.4f\u{00B0} %@", abs(lat), latDir)
        let lonFormatted = String(format: "%.4f\u{00B0} %@", abs(lon), lonDir)
        return .coordinates(latitude: latFormatted, longitude: lonFormatted)
    }

    // MARK: - Standalone Phone Number

    private static func parseStandalonePhone(_ text: String) -> EntityCardSpecimen? {
        guard text.allSatisfy({ $0.isNumber || "+()- .".contains($0) }) else { return nil }
        // Require at least one formatting hint (+, -, (, ), space, or dot) so bare 10-digit IDs don't morph.
        guard text.contains(where: { "+()- .".contains($0) }) else { return nil }
        // Never misclassify 4-octet IPv4 addresses (e.g. `192.168.1.100`, `172.16.254.10`) as dot-formatted phones.
        if looksLikeDotIPv4(text) { return nil }
        let digits = text.filter(\.isNumber)
        let hasPlus = text.hasPrefix("+")
        guard (7...15).contains(digits.count) else { return nil }
        if !hasPlus, digits.count != 10, !(digits.count == 11 && digits.hasPrefix("1")) { return nil }

        // Split leading country/area prefix cleanly when formatted.
        if hasPlus, let space = text.firstIndex(where: { $0 == " " || $0 == "-" }) {
            let prefix = String(text[..<space])
            let body = String(text[text.index(after: space)...]).trimmingCharacters(in: .whitespaces)
            if !body.isEmpty { return .phone(prefix: prefix, body: body) }
        }
        if text.hasPrefix("("), let close = text.firstIndex(of: ")") {
            let prefix = String(text[...close])
            let body = String(text[text.index(after: close)...]).trimmingCharacters(in: .whitespaces)
            if !body.isEmpty { return .phone(prefix: prefix, body: body) }
        }
        return .phone(prefix: nil, body: text)
    }

    private static func looksLikeDotIPv4(_ text: String) -> Bool {
        guard !text.hasPrefix("+"), text.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == ".") }) else {
            return false
        }
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return false }
        return parts.allSatisfy { part in
            (1...3).contains(part.count) && Int(part).map { (0...255).contains($0) } == true
        }
    }

    /// Bounds every string field in JSON-encoded bytes (not just grapheme count) so sealed app-group files cannot
    /// be inflated by combining-mark clusters.
    public func boundedForExport() -> EntityCardSpecimen {
        switch self {
        case let .email(local, domain):
            return .email(
                local: EncodedText.prefix(local, maxCharacters: 64),
                domain: EncodedText.prefix(domain, maxCharacters: 120)
            )
        case let .tracking(carrier, grouped, lastFour):
            return .tracking(
                carrier: EncodedText.prefix(carrier, maxCharacters: 16),
                grouped: EncodedText.prefix(grouped, maxCharacters: 40),
                lastFour: EncodedText.prefix(lastFour, maxCharacters: 8)
            )
        case let .phone(prefix, body):
            let boundedPrefix = prefix.map { EncodedText.prefix($0, maxCharacters: 16) }
            return .phone(
                prefix: boundedPrefix?.isEmpty == true ? nil : boundedPrefix,
                body: EncodedText.prefix(body, maxCharacters: 40)
            )
        case let .coordinates(latitude, longitude):
            return .coordinates(
                latitude: EncodedText.prefix(latitude, maxCharacters: 24),
                longitude: EncodedText.prefix(longitude, maxCharacters: 24)
            )
        case let .eventDate(monthShort, dayNumber, weekdayShort, timeText, title):
            let boundedWeekday = weekdayShort.map { EncodedText.prefix($0, maxCharacters: 16) }
            let boundedTime = timeText.map { EncodedText.prefix($0, maxCharacters: 24) }
            return .eventDate(
                monthShort: EncodedText.prefix(monthShort, maxCharacters: 16),
                dayNumber: EncodedText.prefix(dayNumber, maxCharacters: 8),
                weekdayShort: boundedWeekday?.isEmpty == true ? nil : boundedWeekday,
                timeText: boundedTime?.isEmpty == true ? nil : boundedTime,
                title: EncodedText.prefix(title, maxCharacters: 80)
            )
        case let .address(street, locality):
            let boundedLocality = locality.map { EncodedText.prefix($0, maxCharacters: 80) }
            return .address(
                street: EncodedText.prefix(street, maxCharacters: 80),
                locality: boundedLocality?.isEmpty == true ? nil : boundedLocality
            )
        }
    }

    /// Upper-bound JSON cost of this specimen (strings + enum/key framing) for `QuickInsertSelection` budgets.
    public var encodedMetadataBytes: Int {
        let framing = 96
        switch self {
        case let .email(local, domain):
            return framing + EncodedText.bytes(local) + EncodedText.bytes(domain)
        case let .tracking(carrier, grouped, lastFour):
            return framing + EncodedText.bytes(carrier) + EncodedText.bytes(grouped) + EncodedText.bytes(lastFour)
        case let .phone(prefix, body):
            return framing + EncodedText.bytes(prefix ?? "") + EncodedText.bytes(body)
        case let .coordinates(latitude, longitude):
            return framing + EncodedText.bytes(latitude) + EncodedText.bytes(longitude)
        case let .eventDate(monthShort, dayNumber, weekdayShort, timeText, title):
            return framing
                + EncodedText.bytes(monthShort)
                + EncodedText.bytes(dayNumber)
                + EncodedText.bytes(weekdayShort ?? "")
                + EncodedText.bytes(timeText ?? "")
                + EncodedText.bytes(title)
        case let .address(street, locality):
            return framing + EncodedText.bytes(street) + EncodedText.bytes(locality ?? "")
        }
    }
}
