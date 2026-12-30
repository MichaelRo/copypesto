// SPDX-License-Identifier: MIT
import Foundation

/// Quiet Swiss editorial mini-table specimen for copied spreadsheet cells (TSV from Excel/Numbers/Google Sheets),
/// Markdown pipe tables, and clean multi-row CSV. Strictly linear O(n) over bounded `≤ 500`-char previews; all cells
/// are treated as literal plain text (never evaluated as formulas) and run strictly behind Gate 0 (`!isConcealed`).
public struct TabularSpecimen: Equatable, Sendable {
    public let headers: [String]?
    public let rows: [[String]]
    public let numericColumns: [Bool]
    public let totalRows: Int
    public let totalColumns: Int
    public let isTruncated: Bool

    public static let maxDisplayRows = 4
    public static let maxDisplayColumns = 3

    public init(
        headers: [String]?,
        rows: [[String]],
        numericColumns: [Bool],
        totalRows: Int,
        totalColumns: Int,
        isTruncated: Bool = false
    ) {
        self.headers = headers
        self.rows = rows
        self.numericColumns = numericColumns
        self.totalRows = totalRows
        self.totalColumns = totalColumns
        self.isTruncated = isTruncated
    }

    public static func parse(_ raw: String) -> TabularSpecimen? {
        let clipped = raw.count > CardPreviewText.previewLength
        let bounded = clipped ? String(raw.prefix(CardPreviewText.previewLength)) : raw
        let rawLines = bounded
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "\r")) }
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard rawLines.count >= 2 else { return nil }

        if let tsv = parseTSV(rawLines, wasClipped: clipped) { return tsv }
        if let pipe = parsePipeTable(rawLines, wasClipped: clipped) { return pipe }
        if let csv = parseCSV(rawLines, wasClipped: clipped) { return csv }
        return nil
    }

    // MARK: - TSV (Excel, Numbers, Google Sheets, SQL results)

    private static func parseTSV(_ lines: [String], wasClipped: Bool) -> TabularSpecimen? {
        guard lines[0].contains("\t"), lines[1].contains("\t") else { return nil }
        let parsed = lines.map { line in
            line.split(separator: "\t", omittingEmptySubsequences: false)
                .map { cleanCell(String($0)) }
        }
        guard let norm = normalizeRows(parsed, minRows: 2, range: 2...8) else { return nil }
        return build(
            from: norm.rows,
            columnCount: norm.columnCount,
            forceHeader: false,
            isTruncated: wasClipped || norm.droppedTrailing
        )
    }

    // MARK: - Markdown Pipe Table

    private static func parsePipeTable(_ lines: [String], wasClipped: Bool) -> TabularSpecimen? {
        guard lines.count >= 3,
              lines[0].contains("|"),
              isPipeDivider(lines[1]),
              lines[2].contains("|") else { return nil }
        let contentLines = [lines[0]] + lines.dropFirst(2)
        let parsed = contentLines.map(splitPipeRow)
        guard let norm = normalizeRows(parsed, minRows: 2, range: 2...8) else { return nil }
        return build(
            from: norm.rows,
            columnCount: norm.columnCount,
            forceHeader: true,
            isTruncated: wasClipped || norm.droppedTrailing
        )
    }

    private static func isPipeDivider(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.contains("-"), trimmed.contains("|") else { return false }
        return trimmed.allSatisfy { $0 == "|" || $0 == "-" || $0 == ":" || $0 == " " }
    }

    private static func splitPipeRow(_ line: String) -> [String] {
        var s = line.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("|") { s.removeFirst() }
        if s.hasSuffix("|") { s.removeLast() }
        return s.split(separator: "|", omittingEmptySubsequences: false)
            .map { cleanCell(String($0)) }
    }

    // MARK: - Clean Multi-Row CSV

    private static func parseCSV(_ lines: [String], wasClipped: Bool) -> TabularSpecimen? {
        guard lines.count >= 3,
              lines[0].contains(","),
              lines[1].contains(",") else { return nil }
        let parsed = lines.map(splitCSVRow)
        guard let norm = normalizeRows(parsed, minRows: 3, range: 2...6) else { return nil }
        // Guard against ordinary prose sentences containing commas: tabular cells are compact.
        let allCells = norm.rows.flatMap(\.self)
        guard allCells.allSatisfy({ $0.count <= 48 }) else { return nil }
        let avgLen = allCells.reduce(0) { $0 + $1.count } / max(allCells.count, 1)
        guard avgLen <= 24 else { return nil }
        let hasStructuredCell = allCells.contains(where: isNumericOrCurrency)
        guard hasStructuredCell || norm.rows.count >= 4 else { return nil }
        return build(
            from: norm.rows,
            columnCount: norm.columnCount,
            forceHeader: false,
            isTruncated: wasClipped || norm.droppedTrailing
        )
    }

    private static func splitCSVRow(_ line: String) -> [String] {
        var cells: [String] = []
        var current = ""
        var inQuotes = false
        var idx = line.startIndex
        while idx < line.endIndex {
            let ch = line[idx]
            if ch == "\"" {
                let next = line.index(after: idx)
                if inQuotes, next < line.endIndex, line[next] == "\"" {
                    current.append("\"")
                    idx = line.index(after: next)
                    continue
                }
                inQuotes.toggle()
            } else if ch == ",", !inQuotes {
                cells.append(cleanCell(current))
                current = ""
            } else {
                current.append(ch)
            }
            idx = line.index(after: idx)
        }
        cells.append(cleanCell(current))
        return cells
    }

    // MARK: - Assembly

    private struct NormalizedRows {
        let rows: [[String]]
        let columnCount: Int
        let droppedTrailing: Bool
    }

    /// Enforces uniform column counts while dropping a single incomplete trailing row caused by preview truncation.
    private static func normalizeRows(
        _ rows: [[String]],
        minRows: Int,
        range: ClosedRange<Int>
    )
    -> NormalizedRows? {
        guard let first = rows.first?.count, range.contains(first) else { return nil }
        var effective = rows
        var droppedTrailing = false
        if effective.count > minRows, let last = effective.last, last.count < first {
            effective.removeLast()
            droppedTrailing = true
        }
        guard effective.count >= minRows else { return nil }
        guard effective.allSatisfy({ $0.count == first }) else { return nil }
        // Require at least one non-empty cell per row.
        guard effective.allSatisfy({ $0.contains(where: { !$0.isEmpty }) }) else { return nil }
        return NormalizedRows(rows: effective, columnCount: first, droppedTrailing: droppedTrailing)
    }

    private static func build(
        from parsed: [[String]],
        columnCount: Int,
        forceHeader: Bool,
        isTruncated: Bool
    )
    -> TabularSpecimen? {
        let visibleCols = min(columnCount, maxDisplayColumns)
        let firstRow = parsed[0]
        let bodyCandidates = Array(parsed.dropFirst())
        let looksLikeHeader: Bool = if forceHeader {
            true
        } else if !bodyCandidates.isEmpty {
            !firstRow.contains(where: isNumericOrCurrency)
                && bodyCandidates.contains(where: { row in row.contains(where: isNumericOrCurrency) })
        } else {
            false
        }

        let headers: [String]? = looksLikeHeader ? Array(firstRow.prefix(visibleCols)) : nil
        let dataSource = looksLikeHeader ? bodyCandidates : parsed
        guard !dataSource.isEmpty else { return nil }

        let visibleRows = dataSource.prefix(maxDisplayRows).map { Array($0.prefix(visibleCols)) }
        let numericColumns = (0..<visibleCols).map { col in
            let values = visibleRows.map { $0[col] }.filter { !$0.isEmpty }
            return !values.isEmpty && values.allSatisfy(isNumericOrCurrency)
        }

        return TabularSpecimen(
            headers: headers,
            rows: visibleRows,
            numericColumns: numericColumns,
            totalRows: parsed.count,
            totalColumns: columnCount,
            isTruncated: isTruncated
        )
    }

    private static func cleanCell(_ raw: String) -> String {
        let trimmed = DisplayTextSanitizer.stripBidiOverrides(raw).trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > 24 else { return trimmed }
        return String(trimmed.prefix(23)) + "\u{2026}"
    }

    private static func isNumericOrCurrency(_ cell: String) -> Bool {
        let trimmed = cell.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, trimmed.count <= 20 else { return false }
        var hasDigit = false
        for scalar in trimmed.unicodeScalars {
            if scalar.properties.generalCategory == .decimalNumber {
                hasDigit = true
            } else if ".,+-/%$€£¥₪<>~ ".unicodeScalars.contains(scalar) {
                continue
            } else {
                return false
            }
        }
        return hasDigit
    }
}
