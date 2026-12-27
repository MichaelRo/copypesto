// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// Quiet Swiss editorial mini-table for copied spreadsheet cells (TSV/CSV) and Markdown pipe tables.
struct TabularSpecimenView: View {
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.layoutDirection) private var layoutDirection
    let table: TabularSpecimen
    let cardDimensions: CGSize
    let hasTitle: Bool

    private func scaled(_ base: CGFloat) -> CGFloat {
        CardTextScale.size(base, cardWidth: cardDimensions.width)
    }

    var body: some View {
        let budget = CardLayout.textBlockHeight(for: cardDimensions, hasTitle: hasTitle)
        let rowFont = max(10, scaled(11.5))
        let headerFont = max(10, scaled(10.5))
        let headerReserve: CGFloat = table.headers == nil ? 0 : 18
        let maxRows = max(2, Int((budget - headerReserve - 14) / (rowFont * 1.48)))
        let visibleRows = Array(table.rows.prefix(maxRows))
        let compactColumns = cardDimensions.width < 155 && table.numericColumns.count >= 3
        let shownColIndices: [Int] = if compactColumns {
            [
                0,
                (1..<table.numericColumns.count).last(where: { table.numericColumns[$0] })
                    ?? (table.numericColumns.count - 1)
            ]
        } else {
            Array(0..<table.numericColumns.count)
        }
        let isTruncated = table.isTruncated
            || table.totalRows > (visibleRows.count + (table.headers == nil ? 0 : 1))
            || table.totalColumns > shownColIndices.count

        VStack(alignment: .leading, spacing: 3) {
            Grid(alignment: .leading, horizontalSpacing: cardDimensions.width < 175 ? 5 : 8, verticalSpacing: 3) {
                if let headers = table.headers {
                    rowCells(
                        headers, colIndices: shownColIndices, fontSize: headerFont, weight: .semibold, isHeader: true
                    )
                    Rectangle()
                        .fill(Color.primary.opacity(contrast == .increased ? 0.30 : 0.16))
                        .frame(height: 0.5)
                        .gridCellUnsizedAxes(.horizontal)
                }
                ForEach(Array(visibleRows.enumerated()), id: \.offset) { idx, row in
                    if idx > 0 {
                        Rectangle()
                            .fill(Color.primary.opacity(contrast == .increased ? 0.18 : 0.07))
                            .frame(height: 0.5)
                            .gridCellUnsizedAxes(.horizontal)
                    }
                    rowCells(row, colIndices: shownColIndices, fontSize: rowFont, weight: .regular, isHeader: false)
                }
            }
            if isTruncated {
                let rowSuffix = table.isTruncated ? "+" : ""
                Text("\(table.totalRows)\(rowSuffix) \u{00D7} \(table.totalColumns)")
                    .scaledFont(size: 10, weight: .medium, design: .monospaced, maxScale: 1.1)
                    .monospacedDigit()
                    .foregroundStyle(AdaptiveContrast.quiet(contrast))
                    .padding(.top, 1)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: budget, alignment: .topLeading)
        .clipped()
        .environment(\.layoutDirection, layoutDirection)
    }

    private func rowCells(
        _ cells: [String],
        colIndices: [Int],
        fontSize: CGFloat,
        weight: Font.Weight,
        isHeader: Bool
    )
    -> some View {
        GridRow {
            ForEach(Array(colIndices.enumerated()), id: \.offset) { pos, col in
                let cell = col < cells.count ? cells[col] : ""
                let isNumeric = col < table.numericColumns.count && table.numericColumns[col]
                Text(cell)
                    .scaledFont(size: fontSize, weight: weight, maxScale: 1.1)
                    .monospacedDigit()
                    .foregroundStyle(
                        isHeader
                            ? AnyShapeStyle(AdaptiveContrast.quiet(contrast))
                            : AnyShapeStyle(Color.primary.opacity(0.90))
                    )
                    .lineLimit(1)
                    .minimumScaleFactor(isNumeric ? 0.85 : 1.0)
                    .truncationMode(.tail)
                    .frame(maxWidth: pos == 0 ? .infinity : nil, alignment: isNumeric ? .trailing : .leading)
                    .gridColumnAlignment(isNumeric ? .trailing : .leading)
            }
        }
    }
}
