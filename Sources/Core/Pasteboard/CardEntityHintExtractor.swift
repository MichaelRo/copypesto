// SPDX-License-Identifier: MIT
import Foundation

/// Off-main ingest extractor for non-secret `eventDate` (Mini Calendar Tile) and `address` (Street + Locality) card
/// specimens (C10e–f). Stored inside encrypted `ItemMetadata.entityHint`; NEVER invoked during 60 fps scroll.
public enum CardEntityHintExtractor {
    private static let maxEventLength = 140
    private static let maxAddressLength = 160
    private static let maxUTF8Bytes = 480

    public static func extract(from text: String, calendar: Calendar = .current) -> EntityCardSpecimen? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= maxAddressLength, trimmed.utf8.count <= maxUTF8Bytes else {
            return nil
        }
        // Fast pre-check: both addresses and calendar dates contain at least one digit.
        guard trimmed.contains(where: \.isNumber) else { return nil }
        // Never compete with standalone instant entities (Email, Tracking, Phone, Coordinates) or OTP codes.
        guard EntityCardSpecimen.parseInstant(trimmed) == nil else { return nil }
        guard !ShortTextSpecimen.isLikelyOTPCode(trimmed) else { return nil }

        if let rawAddress = EntityDetector.firstAddress(in: trimmed) {
            return splitAddress(rawAddress).boundedForExport()
        }
        if trimmed.count <= maxEventLength, let details = EntityDetector.firstDate(in: trimmed) {
            return formatEventDate(details, calendar: calendar).boundedForExport()
        }
        return nil
    }

    private static func splitAddress(_ raw: String) -> EntityCardSpecimen {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let comma = cleaned.firstIndex(of: ",") {
            let street = String(cleaned[..<comma]).trimmingCharacters(in: .whitespaces)
            let locality = String(cleaned[cleaned.index(after: comma)...]).trimmingCharacters(in: .whitespaces)
            if !street.isEmpty {
                return .address(street: street, locality: locality.isEmpty ? nil : locality)
            }
        }
        return .address(street: cleaned, locality: nil)
    }

    private static func formatEventDate(
        _ details: EntityDetector.EventDetails,
        calendar: Calendar
    )
    -> EntityCardSpecimen {
        let comps = calendar.dateComponents([.month, .day, .weekday, .hour, .minute], from: details.start)
        let monthIndex = max(1, min(12, comps.month ?? 1)) - 1
        let monthShort = calendar.shortMonthSymbols[monthIndex].uppercased()
        let dayNumber = String(comps.day ?? 1)
        let weekdayShort: String? = comps.weekday.flatMap { day in
            let idx = day - 1
            return calendar.shortWeekdaySymbols.indices.contains(idx)
                ? calendar.shortWeekdaySymbols[idx] : nil
        }
        let timeText: String? = details.hasTime
            ? details.start.formatted(Date.FormatStyle(date: .omitted, time: .shortened, calendar: calendar))
            : nil
        return .eventDate(
            monthShort: monthShort,
            dayNumber: dayNumber,
            weekdayShort: weekdayShort,
            timeText: timeText,
            title: details.title
        )
    }
}
