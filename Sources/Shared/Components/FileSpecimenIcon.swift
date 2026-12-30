// SPDX-License-Identifier: MIT
import SwiftUI

/// Bespoke Pesto tactile stationery icon family for single files, archival Pine-Nut folders, and fanned multi-file
/// stacks. Shared across macOS, iOS, iPadOS, Keyboard, AutoFill, and Widgets without importing `PestoCore` or UIKit.
public struct FileSpecimenIcon: View {
    public enum Family: String, CaseIterable {
        case pdf, code, document, spreadsheet, presentation, imageDesign, video, audio, archive, generic
    }

    public enum MotifVariant: String {
        case standard, braces, vector
    }

    public enum Kind: Equatable {
        case single(family: Family, extensionLabel: String?, variant: MotifVariant = .standard)
        case folder
        case stack(count: Int)
    }

    public enum Size {
        case widget, compact, regular, large

        public var dimensions: CGSize {
            metrics.dimensions
        }

        public var metrics: SizeMetrics {
            switch self {
            case .widget: SizeMetrics(28, 32, 3.5, 7.5, 11.5, .xSmall)
            case .compact: SizeMetrics(32, 38, 4.0, 8.5, 13.0, .small)
            case .regular: SizeMetrics(40, 46, 5.0, 10.5, 15.5, .medium)
            case .large: SizeMetrics(48, 55, 6.0, 12.5, 18.0, .medium)
            }
        }
    }

    public struct SizeMetrics {
        public let dimensions: CGSize
        public let cornerRadius, foldSize, ribbonHeight: CGFloat
        public let dynamicType: DynamicTypeSize

        public init(
            _ width: CGFloat, _ height: CGFloat, _ cornerRadius: CGFloat, _ foldSize: CGFloat,
            _ ribbonHeight: CGFloat, _ dynamicType: DynamicTypeSize
        ) {
            dimensions = CGSize(width: width, height: height)
            (self.cornerRadius, self.foldSize, self.ribbonHeight, self.dynamicType) = (
                cornerRadius, foldSize, ribbonHeight, dynamicType
            )
        }
    }

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast

    public let kind: Kind
    public var size: Size = .regular
    public var isFlattened = false
    public var isDimmed = false

    public init(kind: Kind, size: Size = .regular, isFlattened: Bool = false, isDimmed: Bool = false) {
        (self.kind, self.size, self.isFlattened, self.isDimmed) = (kind, size, isFlattened, isDimmed)
    }

    var isDark: Bool {
        colorScheme == .dark
    }

    var isHighContrast: Bool {
        contrast == .increased
    }

    public var body: some View {
        let dims = size.dimensions
        Group {
            switch kind {
            case let .single(family, label, variant):
                singleSheet(family: family, extensionLabel: label, variant: variant, dims: dims)
            case .folder:
                folderView(dims: dims)
            case let .stack(count):
                stackView(count: count, dims: dims)
            }
        }
        .frame(width: dims.width, height: dims.height)
        .opacity(isDimmed ? 0.45 : 1.0)
        .dynamicTypeSize(size.metrics.dynamicType)
        .accessibilityHidden(true)
    }
}

private extension FileSpecimenIcon {
    struct MotifBox {
        let width: CGFloat
        let height: CGFloat
        let contentWidth: CGFloat
        let centerY: CGFloat
        let strokeColor: Color
        let mutedLine: Color
        let lineStroke: CGFloat
    }

    static func rgb(_ red: Double, _ green: Double, _ blue: Double) -> Color {
        Color(red: red, green: green, blue: blue)
    }

    static func ribbonColor(for family: Family, dark: Bool) -> Color {
        let pair: (light: Color, dark: Color) = switch family {
        case .pdf: (rgb(0.722, 0.196, 0.180), rgb(0.949, 0.545, 0.510))
        case .code: (rgb(0.184, 0.478, 0.286), rgb(0.427, 0.745, 0.522))
        case .document: (rgb(0.141, 0.365, 0.659), rgb(0.498, 0.702, 0.961))
        case .spreadsheet: (rgb(0.118, 0.420, 0.259), rgb(0.400, 0.769, 0.565))
        case .presentation: (rgb(0.690, 0.290, 0.071), rgb(0.941, 0.635, 0.400))
        case .imageDesign: (rgb(0.439, 0.231, 0.698), rgb(0.761, 0.600, 0.949))
        case .video: (rgb(0.710, 0.263, 0.110), rgb(0.941, 0.576, 0.431))
        case .audio: (rgb(0.620, 0.165, 0.388), rgb(0.918, 0.533, 0.722))
        case .archive: (rgb(0.518, 0.373, 0.031), rgb(0.890, 0.753, 0.290))
        case .generic: (rgb(0.337, 0.369, 0.349), rgb(0.639, 0.671, 0.651))
        }
        return dark ? pair.dark : pair.light
    }

    var paperGradient: LinearGradient {
        let colors = isDark
            ? [Self.rgb(0.220, 0.239, 0.220), Self.rgb(0.184, 0.204, 0.188)]
            : [Self.rgb(0.980, 0.969, 0.933), Self.rgb(0.949, 0.925, 0.878)]
        return LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom)
    }

    var borderColor: Color {
        if isFlattened { return Color.primary.opacity(isHighContrast ? 0.72 : 0.45) }
        return isDark
            ? Self.rgb(0.965, 0.937, 0.851).opacity(isHighContrast ? 0.48 : 0.18)
            : Self.rgb(0.169, 0.184, 0.165).opacity(isHighContrast ? 0.55 : 0.18)
    }

    func singleSheet(family: Family, extensionLabel: String?, variant: MotifVariant, dims: CGSize) -> some View {
        let spec = size.metrics
        let shape = DogEaredPageShape(cornerRadius: spec.cornerRadius, foldSize: spec.foldSize)
        let ribbonColor = Self.ribbonColor(for: family, dark: isDark)
        let ribbonInk = isFlattened ? Color.primary : (isDark ? Self.rgb(0.122, 0.137, 0.125) : .white)
        let hasRibbon = extensionLabel?.isEmpty == false
        let ribbonHeight = hasRibbon ? spec.ribbonHeight : 0
        let motifSize = CGSize(width: dims.width, height: dims.height - ribbonHeight)

        return ZStack(alignment: .topLeading) {
            if isFlattened {
                shape.fill(Color.primary.opacity(0.08))
            } else if isDark {
                shape.fill(paperGradient)
            } else {
                // Flat offset edge instead of custom-path `.shadow` avoids offscreen CoreAnimation rasterization (X4).
                shape.fill(Color.black.opacity(0.045)).offset(y: 1)
                shape.fill(paperGradient)
            }
            VStack(spacing: 0) {
                motifCanvas(
                    family: family, variant: variant, accentColor: isFlattened ? .primary : ribbonColor,
                    area: motifSize, hasRibbon: hasRibbon
                )
                .frame(width: motifSize.width, height: motifSize.height)
                if let label = extensionLabel, !label.isEmpty {
                    ribbonStrip(
                        label: label,
                        color: ribbonColor,
                        ink: ribbonInk,
                        width: dims.width,
                        height: ribbonHeight
                    )
                }
            }
            .clipShape(shape)
            dogEarFold(familyColor: ribbonColor, dims: dims)
            shape.strokeBorder(borderColor, lineWidth: isHighContrast ? 1.25 : 0.75)
        }
    }

    func ribbonStrip(label: String, color: Color, ink: Color, width: CGFloat, height: CGFloat) -> some View {
        ZStack {
            Rectangle().fill(isFlattened ? Color.primary.opacity(0.14) : color)
            Text(label)
                .font(.caption2.monospaced().weight(.bold))
                .tracking(-0.2)
                .foregroundStyle(ink)
                .lineLimit(1)
                .minimumScaleFactor(0.55)
                .padding(.horizontal, 2.5)
        }
        .frame(width: width, height: height)
        .overlay(alignment: .top) {
            Rectangle().fill(isFlattened ? Color.primary.opacity(0.25) : color.opacity(0.28)).frame(height: 0.5)
        }
    }

    func dogEarFold(familyColor: Color, dims: CGSize) -> some View {
        let fold = size.metrics.foldSize
        let flap = Path { path in
            let startX = dims.width - fold
            path.move(to: CGPoint(x: startX, y: 0))
            path.addLine(to: CGPoint(x: dims.width, y: fold))
            path.addLine(to: CGPoint(x: startX + 1.5, y: fold))
            path.addQuadCurve(to: CGPoint(x: startX, y: fold - 1.5), control: CGPoint(x: startX, y: fold))
            path.closeSubpath()
        }
        let flapFill: Color = if isFlattened {
            Color.primary.opacity(0.16)
        } else if isDark {
            Self.rgb(0.263, 0.286, 0.263)
        } else {
            Self.rgb(0.918, 0.890, 0.824)
        }
        return ZStack {
            if !isFlattened {
                flap.fill(Color.black.opacity(isDark ? 0.24 : 0.08))
                    .offset(x: -0.75, y: 1.0)
            }
            flap.fill(flapFill)
            if !isFlattened {
                flap.fill(familyColor.opacity(isDark ? 0.18 : 0.13))
            }
        }
    }

    func motifCanvas(
        family: Family, variant: MotifVariant, accentColor: Color, area: CGSize, hasRibbon: Bool
    )
    -> some View {
        let strokeColor = accentColor.opacity(isHighContrast ? 1.0 : (isDark ? 0.90 : 0.84))
        let mutedLine = Color.primary.opacity(isHighContrast ? 0.45 : (isDark ? 0.28 : 0.24))
        let lineStroke: CGFloat = size == .large ? 1.5 : 1.25
        let box = MotifBox(
            width: area.width,
            height: area.height,
            contentWidth: max(8, area.width - max(5, area.width * 0.16) * 2),
            centerY: area.height * (hasRibbon ? 0.56 : 0.54),
            strokeColor: strokeColor,
            mutedLine: mutedLine,
            lineStroke: lineStroke
        )
        return ZStack(alignment: .topLeading) {
            Color.clear
            motifContent(family: family, variant: variant, box: box)
        }
    }

    @ViewBuilder
    func motifContent(family: Family, variant: MotifVariant, box: MotifBox) -> some View {
        switch family {
        case .pdf:
            ruledMotif(
                headColor: box.strokeColor,
                fracs: [0.56, 0.88, 0.68],
                headHeight: size == .large ? 2.8 : 2.2,
                box: box
            )
        case .code: codeMotif(braces: variant == .braces, box: box)
        case .document:
            ruledMotif(headColor: box.strokeColor.opacity(0.85), fracs: [0.68, 0.92, 0.58], headHeight: 1.8, box: box)
        case .spreadsheet: spreadsheetMotif(box: box)
        case .presentation: presentationMotif(box: box)
        case .imageDesign: imageMotif(isVector: variant == .vector, box: box)
        case .video: videoMotif(box: box)
        case .audio: audioMotif(box: box)
        case .archive: archiveMotif(box: box)
        case .generic:
            VStack(alignment: .leading, spacing: 2.5) {
                Capsule().fill(box.mutedLine).frame(width: box.contentWidth * 0.78, height: 1.6)
                Capsule().fill(box.mutedLine).frame(width: box.contentWidth * 0.56, height: 1.6)
            }
            .position(x: box.width * 0.47, y: box.centerY)
        }
    }

    func ruledMotif(
        headColor: Color, fracs: [CGFloat], headHeight: CGFloat, box: MotifBox
    )
    -> some View {
        VStack(alignment: .leading, spacing: size == .widget ? 2 : 2.5) {
            Capsule().fill(headColor).frame(width: box.contentWidth * fracs[0], height: headHeight)
            Capsule().fill(box.mutedLine).frame(width: box.contentWidth * fracs[1], height: 1.5)
            Capsule().fill(box.mutedLine).frame(width: box.contentWidth * fracs[2], height: 1.5)
        }
        .position(x: box.width * 0.47, y: box.centerY)
    }

    func spreadsheetMotif(box: MotifBox) -> some View {
        let gridW = box.contentWidth * 0.82
        let gridH = min(box.height * 0.52, gridW * 0.68)
        return ZStack(alignment: .top) {
            RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                .fill(box.strokeColor.opacity(0.22))
                .frame(width: gridW, height: gridH * 0.36)
            Path { path in
                path.addRoundedRect(
                    in: CGRect(x: 0, y: 0, width: gridW, height: gridH),
                    cornerSize: CGSize(width: 1.5, height: 1.5)
                )
                path.move(to: CGPoint(x: 0, y: gridH * 0.36))
                path.addLine(to: CGPoint(x: gridW, y: gridH * 0.36))
                path.move(to: CGPoint(x: 0, y: gridH * 0.68))
                path.addLine(to: CGPoint(x: gridW, y: gridH * 0.68))
                path.move(to: CGPoint(x: gridW * 0.44, y: 0))
                path.addLine(to: CGPoint(x: gridW * 0.44, y: gridH))
            }
            .stroke(box.strokeColor, lineWidth: 1.0)
            .frame(width: gridW, height: gridH)
        }
        .position(x: box.width * 0.47, y: box.centerY)
    }

    func presentationMotif(box: MotifBox) -> some View {
        let slideW = box.contentWidth * 0.86
        let slideH = min(box.height * 0.50, slideW * 0.64)
        return ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 2, style: .continuous).stroke(box.strokeColor, lineWidth: box.lineStroke)
            HStack(spacing: 2) {
                Circle().fill(box.strokeColor).frame(width: 3, height: 3)
                Capsule().fill(box.mutedLine).frame(width: slideW * 0.42, height: 1.5)
            }
            .padding(.top, slideH * 0.36)
            .padding(.leading, 3)
        }
        .frame(width: slideW, height: slideH)
        .position(x: box.width * 0.47, y: box.centerY)
    }

    func videoMotif(box: MotifBox) -> some View {
        let radius = min(box.contentWidth, box.height) * 0.28
        return Path { path in
            path.move(to: CGPoint(x: -radius * 0.65, y: -radius * 0.85))
            path.addLine(to: CGPoint(x: radius * 0.95, y: 0))
            path.addLine(to: CGPoint(x: -radius * 0.65, y: radius * 0.85))
            path.closeSubpath()
        }
        .fill(box.strokeColor)
        .offset(x: box.width * 0.48, y: box.centerY)
    }

    func audioMotif(box: MotifBox) -> some View {
        let heights: [CGFloat] = [0.38, 0.82, 1.0, 0.66, 0.42]
        let maxBarH = min(box.height * 0.52, 13)
        return HStack(alignment: .center, spacing: size == .widget ? 1.5 : 2) {
            ForEach(Array(heights.enumerated()), id: \.offset) { _, frac in
                Capsule()
                    .fill(box.strokeColor)
                    .frame(width: size == .large ? 2.0 : 1.6, height: max(3, maxBarH * frac))
            }
        }
        .position(x: box.width * 0.48, y: box.centerY)
    }

    func archiveMotif(box: MotifBox) -> some View {
        let toothW: CGFloat = size == .large ? 4.2 : 3.4
        return VStack(spacing: 1.5) {
            ForEach(0..<4, id: \.self) { row in
                Capsule()
                    .fill(row == 3 ? box.strokeColor : box.strokeColor.opacity(0.75))
                    .frame(width: toothW, height: 1.6)
                    .offset(x: row.isMultiple(of: 2) ? -1.8 : 1.8)
            }
        }
        .position(x: box.width * 0.47, y: box.centerY)
    }

    func codeMotif(braces: Bool, box: MotifBox) -> some View {
        let span: CGFloat = size == .widget ? 11 : (size == .large ? 16 : 13.5)
        let halfH: CGFloat = size == .widget ? 4.2 : (size == .large ? 6.0 : 5.0)
        return Path { path in
            if braces {
                for sign: CGFloat in [-1, 1] {
                    let edgeX = sign * span * 0.42
                    let inner = edgeX - sign * 2.5
                    let stem = edgeX - sign * 1.0
                    let tip = edgeX + sign * 0.8
                    path.move(to: CGPoint(x: inner, y: -halfH))
                    path.addQuadCurve(to: CGPoint(x: stem, y: -halfH * 0.4), control: CGPoint(x: stem, y: -halfH))
                    path.addLine(to: CGPoint(x: stem, y: -1.2))
                    path.addLine(to: CGPoint(x: tip, y: 0))
                    path.addLine(to: CGPoint(x: stem, y: 1.2))
                    path.addLine(to: CGPoint(x: stem, y: halfH * 0.4))
                    path.addQuadCurve(to: CGPoint(x: inner, y: halfH), control: CGPoint(x: stem, y: halfH))
                }
            } else {
                for sign: CGFloat in [-1, 1] {
                    path.move(to: CGPoint(x: sign * span * 0.16, y: -halfH * 0.82))
                    path.addLine(to: CGPoint(x: sign * span * 0.46, y: 0))
                    path.addLine(to: CGPoint(x: sign * span * 0.16, y: halfH * 0.82))
                }
            }
        }
        .stroke(box.strokeColor, style: StrokeStyle(lineWidth: box.lineStroke, lineCap: .round, lineJoin: .round))
        .offset(x: box.width * 0.48, y: box.centerY)
    }

    func imageMotif(isVector: Bool, box: MotifBox) -> some View {
        let frameW = box.contentWidth * 0.84
        let frameH = min(box.height * 0.52, frameW * 0.72)
        return Group {
            if isVector {
                let d = min(frameW, frameH) * 0.46
                Path { path in
                    path.addLines([.init(x: 0, y: -d), .init(x: d, y: 0), .init(x: 0, y: d), .init(x: -d, y: 0)])
                    path.closeSubpath()
                }
                .stroke(box.strokeColor, style: StrokeStyle(lineWidth: box.lineStroke, lineJoin: .round))
                .offset(x: box.width * 0.47, y: box.centerY)
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: 2, style: .continuous).stroke(box.strokeColor, lineWidth: 1.0)
                    Path { path in
                        path.addLines([
                            .init(x: 1.5, y: frameH - 1.5), .init(x: frameW * 0.36, y: frameH * 0.45),
                            .init(x: frameW * 0.56, y: frameH * 0.72), .init(x: frameW * 0.74, y: frameH * 0.52),
                            .init(x: frameW - 1.5, y: frameH - 1.5)
                        ])
                        path.closeSubpath()
                    }
                    .fill(box.strokeColor.opacity(0.65))
                    Circle().fill(box.strokeColor).frame(width: 2.5, height: 2.5)
                        .position(x: frameW * 0.72, y: frameH * 0.28)
                }
                .frame(width: frameW, height: frameH)
                .position(x: box.width * 0.47, y: box.centerY)
            }
        }
    }

    func folderView(dims: CGSize) -> some View {
        let folderW = dims.width
        let folderH = dims.height * 0.74
        let tabH = max(4.0, folderH * 0.16)
        let rad = size.metrics.cornerRadius
        let backFill: Color = isFlattened
            ? Color.primary.opacity(0.10)
            : (isDark ? Self.rgb(0.302, 0.271, 0.220) : Self.rgb(0.871, 0.792, 0.635))
        let frontColors = isDark
            ? [Self.rgb(0.380, 0.341, 0.278), Self.rgb(0.318, 0.282, 0.231)]
            : [Self.rgb(0.949, 0.894, 0.769), Self.rgb(0.898, 0.824, 0.667)]
        let strokeColor: Color = if isFlattened {
            Color.primary.opacity(isHighContrast ? 0.70 : 0.45)
        } else if isDark {
            Self.rgb(0.922, 0.851, 0.706).opacity(isHighContrast ? 0.58 : 0.26)
        } else {
            Self.rgb(0.420, 0.333, 0.157).opacity(isHighContrast ? 0.58 : 0.32)
        }
        let backPath = folderBackPath(width: folderW, height: folderH, tabHeight: tabH, radius: rad)
        let strokeWidth: CGFloat = isHighContrast ? 1.25 : 0.75
        return ZStack(alignment: .bottom) {
            if !isFlattened, !isDark {
                backPath.fill(Color.black.opacity(0.045)).offset(y: 1)
            }
            backPath.fill(backFill)
                .overlay { backPath.stroke(strokeColor, lineWidth: strokeWidth) }
            if !isFlattened {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(isDark ? Self.rgb(0.847, 0.824, 0.753).opacity(0.35) : Self.rgb(0.980, 0.969, 0.933))
                    .frame(width: folderW - 6, height: folderH - tabH - 2.5)
                    .offset(y: -2.5)
            }
            RoundedRectangle(cornerRadius: rad * 0.9, style: .continuous)
                .fill(isFlattened
                    ? AnyShapeStyle(Color.primary.opacity(0.14))
                    : AnyShapeStyle(LinearGradient(colors: frontColors, startPoint: .top, endPoint: .bottom)))
                .overlay(alignment: .top) {
                    if !isFlattened {
                        Capsule()
                            .fill(isDark ? Self.rgb(0.965, 0.937, 0.851).opacity(0.14) : Color.white.opacity(0.55))
                            .frame(height: 0.75)
                            .padding(.horizontal, rad * 0.8)
                            .padding(.top, 0.75)
                    }
                }
                .overlay {
                    RoundedRectangle(cornerRadius: rad * 0.9, style: .continuous)
                        .strokeBorder(strokeColor, lineWidth: strokeWidth)
                }
                .frame(width: folderW, height: folderH - tabH - 2.5)
        }
        .frame(width: folderW, height: folderH)
    }

    func folderBackPath(width: CGFloat, height: CGFloat, tabHeight: CGFloat, radius: CGFloat) -> Path {
        let tabW = width * 0.44
        return Path { path in
            path.move(to: CGPoint(x: 0, y: radius))
            path.addQuadCurve(to: CGPoint(x: radius, y: 0), control: CGPoint(x: 0, y: 0))
            path.addLine(to: CGPoint(x: tabW - 3, y: 0))
            path.addLine(to: CGPoint(x: tabW + 2.5, y: tabHeight))
            path.addLine(to: CGPoint(x: width - radius, y: tabHeight))
            path.addQuadCurve(to: CGPoint(x: width, y: tabHeight + radius), control: CGPoint(x: width, y: tabHeight))
            path.addLine(to: CGPoint(x: width, y: height - radius))
            path.addQuadCurve(to: CGPoint(x: width - radius, y: height), control: CGPoint(x: width, y: height))
            path.addLine(to: CGPoint(x: radius, y: height))
            path.addQuadCurve(to: CGPoint(x: 0, y: height - radius), control: CGPoint(x: 0, y: height))
            path.closeSubpath()
        }
    }

    func stackView(count: Int, dims: CGSize) -> some View {
        let spec = size.metrics
        let sheetW = dims.width * 0.76
        let sheetH = dims.height * 0.78
        let sheetShape = DogEaredPageShape(
            cornerRadius: max(3, spec.cornerRadius * 0.8),
            foldSize: spec.foldSize * 0.72
        )
        let backPaper: Color = isFlattened
            ? Color.primary.opacity(0.06)
            : (isDark ? Self.rgb(0.173, 0.192, 0.176) : Self.rgb(0.937, 0.918, 0.851))

        return ZStack(alignment: .bottomTrailing) {
            ZStack {
                sheetShape
                    .fill(backPaper)
                    .overlay { sheetShape.strokeBorder(borderColor, lineWidth: isHighContrast ? 1.15 : 0.7) }
                    .frame(width: sheetW, height: sheetH)
                    .rotationEffect(.degrees(-7))
                    .offset(x: -dims.width * 0.09, y: dims.height * 0.03)
                frontStackSheet(shape: sheetShape, width: sheetW, height: sheetH)
                    .rotationEffect(.degrees(4))
                    .offset(x: dims.width * 0.06, y: -dims.height * 0.02)
            }
            .frame(width: dims.width, height: dims.height)
            if count > 1 { stackCountPill(count: count) }
        }
    }

    func frontStackSheet(shape: DogEaredPageShape, width: CGFloat, height: CGFloat) -> some View {
        ZStack {
            if isFlattened {
                shape.fill(Color.primary.opacity(0.10))
            } else if isDark {
                shape.fill(paperGradient)
            } else {
                shape.fill(Color.black.opacity(0.055)).offset(y: 1)
                shape.fill(paperGradient)
            }
            VStack(alignment: .leading, spacing: 2.5) {
                Capsule().fill(Color.primary.opacity(isHighContrast ? 0.45 : (isDark ? 0.28 : 0.22)))
                    .frame(width: width * 0.56, height: 1.6)
                Capsule().fill(Color.primary.opacity(isHighContrast ? 0.36 : (isDark ? 0.22 : 0.16)))
                    .frame(width: width * 0.42, height: 1.6)
            }
            .offset(x: -1, y: -1)
            shape.strokeBorder(borderColor, lineWidth: isHighContrast ? 1.2 : 0.75)
        }
        .frame(width: width, height: height)
    }

    func stackCountPill(count: Int) -> some View {
        let badgeFill = isFlattened ? Color.primary.opacity(0.18) : Self.ribbonColor(for: .code, dark: isDark)
        let badgeInk = isFlattened ? Color.primary : (isDark ? Self.rgb(0.122, 0.137, 0.125) : .white)
        return Text(count > 99 ? "99+" : "\(count)")
            .font(.caption2.monospaced().weight(.bold))
            .foregroundStyle(badgeInk)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .padding(.horizontal, 4.5)
            .padding(.vertical, 1)
            .background(badgeFill, in: Capsule())
            .overlay {
                if !isFlattened {
                    Capsule().strokeBorder(isDark ? Self.rgb(0.15, 0.17, 0.15) : .white, lineWidth: 1)
                }
            }
            .offset(x: 2, y: 1)
    }
}

private struct DogEaredPageShape: InsettableShape {
    let cornerRadius: CGFloat
    let foldSize: CGFloat
    var insetAmount: CGFloat = 0

    func inset(by amount: CGFloat) -> DogEaredPageShape {
        var copy = self
        copy.insetAmount += amount
        return copy
    }

    func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: insetAmount, dy: insetAmount)
        let rad = max(1, cornerRadius - insetAmount * 0.5)
        let fold = max(2, foldSize - insetAmount * 0.5)
        var path = Path()
        path.move(to: CGPoint(x: r.minX + rad, y: r.minY))
        path.addLine(to: CGPoint(x: r.maxX - fold, y: r.minY))
        path.addLine(to: CGPoint(x: r.maxX, y: r.minY + fold))
        path.addLine(to: CGPoint(x: r.maxX, y: r.maxY - rad))
        path.addQuadCurve(to: CGPoint(x: r.maxX - rad, y: r.maxY), control: CGPoint(x: r.maxX, y: r.maxY))
        path.addLine(to: CGPoint(x: r.minX + rad, y: r.maxY))
        path.addQuadCurve(to: CGPoint(x: r.minX, y: r.maxY - rad), control: CGPoint(x: r.minX, y: r.maxY))
        path.addLine(to: CGPoint(x: r.minX, y: r.minY + rad))
        path.addQuadCurve(to: CGPoint(x: r.minX + rad, y: r.minY), control: CGPoint(x: r.minX, y: r.minY))
        path.closeSubpath()
        return path
    }
}
