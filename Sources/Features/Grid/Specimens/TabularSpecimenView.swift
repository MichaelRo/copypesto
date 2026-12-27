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
        let isTruncated = table.isTruncated
            || table.totalRows > (table.rows.count + (table.headers == nil ? 0 : 1))
            || table.totalColumns > table.numericColumns.count

        VStack(alignment: .leading, spacing: 3) {
            Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 3) {
                if let headers = table.headers {
                    rowCells(headers, fontSize: headerFont, weight: .semibold, isHeader: true)
                    Rectangle()
                        .fill(Color.primary.opacity(contrast == .increased ? 0.30 : 0.16))
                        .frame(height: 0.5)
                        .gridCellUnsizedAxes(.horizontal)
                }
                ForEach(Array(table.rows.prefix(4).enumerated()), id: \.offset) { idx, row in
                    if idx > 0 {
                        Rectangle()
                            .fill(Color.primary.opacity(contrast == .increased ? 0.18 : 0.07))
                            .frame(height: 0.5)
                            .gridCellUnsizedAxes(.horizontal)
                    }
                    rowCells(row, fontSize: rowFont, weight: .regular, isHeader: false)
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
        .environment(\.layoutDirection, layoutDirection)
    }

    private func rowCells(_ cells: [String], fontSize: CGFloat, weight: Font.Weight, isHeader: Bool) -> some View {
        GridRow {
            ForEach(Array(cells.enumerated()), id: \.offset) { col, cell in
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
                    .truncationMode(.tail)
                    .frame(maxWidth: col == 0 ? .infinity : nil, alignment: isNumeric ? .trailing : .leading)
                    .gridColumnAlignment(isNumeric ? .trailing : .leading)
            }
        }
    }
}
