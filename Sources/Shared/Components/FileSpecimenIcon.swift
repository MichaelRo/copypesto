// SPDX-License-Identifier: MIT
import SwiftUI

/// Bespoke Pesto tactile stationery icon family for single files, archival Pine-Nut folders, and fanned multi-file
/// stacks. Shared across macOS, iOS, iPadOS, Keyboard, AutoFill, and Widgets without importing `PestoCore` or UIKit.
struct FileSpecimenIcon: View {
    enum Family: String, CaseIterable {
        case pdf, code, document, spreadsheet, presentation, imageDesign, video, audio, archive, generic
    }

    enum MotifVariant: String {
        case standard, braces, vector
    }

    enum Kind: Equatable {
        case single(family: Family, extensionLabel: String?, variant: MotifVariant = .standard)
        case folder
        case stack(count: Int)
    }

    enum Size {
        case widget, compact, regular, large

        var dimensions: CGSize {
            switch self {
            case .widget: CGSize(width: 28, height: 32)
            case .compact: CGSize(width: 32, height: 38)
            case .regular: CGSize(width: 40, height: 46)
            case .large: CGSize(width: 48, height: 55)
            }
        }

        var cornerRadius: CGFloat {
            switch self {
            case .widget: 3.5
            case .compact: 4.0
            case .regular: 5.0
            case .large: 6.0
            }
        }

        var foldSize: CGFloat {
            switch self {
            case .widget: 7.5
            case .compact: 8.5
            case .regular: 10.5
            case .large: 12.5
            }
        }

        var ribbonHeight: CGFloat {
            switch self {
            case .widget: 11.5
            case .compact: 13.0
            case .regular: 15.5
            case .large: 18.0
            }
        }
    }

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast

    let kind: Kind
    var size: Size = .regular
    var isFlattened = false
    var isDimmed = false

    var isDark: Bool {
        colorScheme == .dark
    }

    var isHighContrast: Bool {
        contrast == .increased
    }

    var body: some View {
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
            : Self.rgb(0.169, 0.184, 0.165).opacity(isHighContrast ? 0.45 : 0.18)
    }

    func singleSheet(family: Family, extensionLabel: String?, variant: MotifVariant, dims: CGSize) -> some View {
        let shape = DogEaredPageShape(cornerRadius: size.cornerRadius, foldSize: size.foldSize)
        let ribbonColor = Self.ribbonColor(for: family, dark: isDark)
        let ribbonInk = isFlattened ? Color.primary : (isDark ? Self.rgb(0.122, 0.137, 0.125) : .white)
        let hasRibbon = extensionLabel?.isEmpty == false
        let ribbonHeight = hasRibbon ? size.ribbonHeight : 0

        return ZStack(alignment: .topLeading) {
            if isFlattened {
                shape.fill(Color.primary.opacity(0.08))
            } else {
                shape.fill(paperGradient)
            }
            VStack(spacing: 0) {
                motifCanvas(family: family, variant: variant, accentColor: isFlattened ? .primary : ribbonColor)
                    .frame(width: dims.width, height: dims.height - ribbonHeight)
                    .padding(.top, hasRibbon ? 1 : 0)
                if let label = extensionLabel, !label.isEmpty {
                    ribbonStrip(
                        label: label,
                        color: ribbonColor,
                        ink: ribbonInk,
                        size: CGSize(width: dims.width, height: ribbonHeight)
                    )
                }
            }
            .clipShape(shape)
            dogEarFold(familyColor: ribbonColor, dims: dims)
            shape.strokeBorder(borderColor, lineWidth: isHighContrast ? 1.25 : 0.75)
        }
        .shadow(color: isFlattened || isDark ? .clear : Color.black.opacity(0.06), radius: 1.5, y: 1)
    }

    func ribbonStrip(label: String, color: Color, ink: Color, size ribbonSize: CGSize) -> some View {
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
        .frame(width: ribbonSize.width, height: ribbonSize.height)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(isFlattened ? Color.primary.opacity(0.25) : color.opacity(0.28))
                .frame(height: 0.5)
        }
    }

    func dogEarFold(familyColor: Color, dims: CGSize) -> some View {
        let fold = size.foldSize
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
        return flap
            .fill(flapFill)
            .overlay { if !isFlattened { flap.fill(familyColor.opacity(isDark ? 0.18 : 0.13)) } }
            .shadow(
                color: isFlattened ? .clear : Color.black.opacity(isDark ? 0.22 : 0.08),
                radius: 0.8,
                x: -0.5,
                y: 0.8
            )
    }

    func motifCanvas(family: Family, variant: MotifVariant, accentColor: Color) -> some View {
        let strokeColor = accentColor.opacity(isHighContrast ? 1.0 : (isDark ? 0.90 : 0.84))
        let mutedLine = Color.primary.opacity(isHighContrast ? 0.45 : (isDark ? 0.28 : 0.24))
        let lineStroke: CGFloat = size == .large ? 1.5 : 1.25
        return GeometryReader { geo in
            let box = MotifBox(
                width: geo.size.width,
                height: geo.size.height,
                contentWidth: max(8, geo.size.width - max(5, geo.size.width * 0.16) * 2),
                centerY: geo.size.height * 0.54,
                strokeColor: strokeColor,
                mutedLine: mutedLine,
                lineStroke: lineStroke
            )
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
        case .code:
            codeMotif(braces: variant == .braces, box: box)
        case .document:
            ruledMotif(headColor: box.strokeColor.opacity(0.85), fracs: [0.68, 0.92, 0.58], headHeight: 1.8, box: box)
        case .spreadsheet:
            spreadsheetMotif(box: box)
        case .presentation:
            presentationMotif(box: box)
        case .imageDesign:
            imageMotif(isVector: variant == .vector, box: box)
        case .video:
            videoMotif(box: box)
        case .audio:
            audioMotif(box: box)
        case .archive:
            archiveMotif(box: box)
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
                let diag = min(frameW, frameH) * 0.46
                Path { path in
                    path.move(to: CGPoint(x: 0, y: -diag))
                    path.addLine(to: CGPoint(x: diag, y: 0))
                    path.addLine(to: CGPoint(x: 0, y: diag))
                    path.addLine(to: CGPoint(x: -diag, y: 0))
                    path.closeSubpath()
                }
                .stroke(box.strokeColor, style: StrokeStyle(lineWidth: box.lineStroke, lineJoin: .round))
                .offset(x: box.width * 0.47, y: box.centerY)
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: 2, style: .continuous).stroke(box.strokeColor, lineWidth: 1.0)
                    Path { path in
                        path.move(to: CGPoint(x: 1.5, y: frameH - 1.5))
                        path.addLine(to: CGPoint(x: frameW * 0.36, y: frameH * 0.45))
                        path.addLine(to: CGPoint(x: frameW * 0.56, y: frameH * 0.72))
                        path.addLine(to: CGPoint(x: frameW * 0.74, y: frameH * 0.52))
                        path.addLine(to: CGPoint(x: frameW - 1.5, y: frameH - 1.5))
                        path.closeSubpath()
                    }
                    .fill(box.strokeColor.opacity(0.65))
                    Circle().fill(box.strokeColor).frame(width: 2.5, height: 2.5).position(
                        x: frameW * 0.72,
                        y: frameH * 0.28
                    )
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
        let rad = size.cornerRadius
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
        return ZStack(alignment: .bottom) {
            folderBackPath(width: folderW, height: folderH, tabHeight: tabH, radius: rad).fill(backFill)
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
                        .strokeBorder(strokeColor, lineWidth: isHighContrast ? 1.25 : 0.75)
                }
                .frame(width: folderW, height: folderH - tabH - 2.5)
        }
        .frame(width: folderW, height: folderH)
        .shadow(color: isFlattened || isDark ? .clear : Color.black.opacity(0.06), radius: 1.5, y: 1)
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
        let sheetW = dims.width * 0.76
        let sheetH = dims.height * 0.78
        let sheetShape = DogEaredPageShape(
            cornerRadius: max(3, size.cornerRadius * 0.8),
            foldSize: size.foldSize * 0.72
        )
        let backPaper: Color = isFlattened
            ? Color.primary.opacity(0.06)
            : (isDark ? Self.rgb(0.173, 0.192, 0.176) : Self.rgb(0.937, 0.918, 0.851))
        let countText = count > 99 ? "99+" : "\(count)"
        let badgeFill = isFlattened ? Color.primary.opacity(0.18) : Self.ribbonColor(for: .code, dark: isDark)
        let badgeInk = isFlattened ? Color.primary : (isDark ? Self.rgb(0.122, 0.137, 0.125) : .white)

        return ZStack(alignment: .bottomTrailing) {
            ZStack {
                sheetShape
                    .fill(backPaper)
                    .overlay { sheetShape.strokeBorder(borderColor, lineWidth: isHighContrast ? 1.15 : 0.7) }
                    .frame(width: sheetW, height: sheetH)
                    .rotationEffect(.degrees(-7))
                    .offset(x: -dims.width * 0.09, y: dims.height * 0.03)
                ZStack {
                    sheetShape
                        .fill(isFlattened ? AnyShapeStyle(Color.primary.opacity(0.10)) : AnyShapeStyle(paperGradient))
                    VStack(alignment: .leading, spacing: 2.5) {
                        Capsule().fill(Color.primary.opacity(isDark ? 0.28 : 0.22)).frame(
                            width: sheetW * 0.56,
                            height: 1.6
                        )
                        Capsule().fill(Color.primary.opacity(isDark ? 0.22 : 0.16)).frame(
                            width: sheetW * 0.42,
                            height: 1.6
                        )
                    }
                    .offset(x: -1, y: -1)
                    sheetShape.strokeBorder(borderColor, lineWidth: isHighContrast ? 1.2 : 0.75)
                }
                .frame(width: sheetW, height: sheetH)
                .rotationEffect(.degrees(4))
                .offset(x: dims.width * 0.06, y: -dims.height * 0.02)
                .shadow(color: isFlattened || isDark ? .clear : Color.black.opacity(0.08), radius: 1.5, y: 1)
            }
            .frame(width: dims.width, height: dims.height)

            if count > 1 {
                Text(countText)
                    .font(.caption2.monospaced().weight(.bold))
                    .foregroundStyle(badgeInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .padding(.horizontal, 4.5)
                    .padding(.vertical, 1)
                    .background(badgeFill, in: Capsule())
                    .overlay {
                        Capsule().strokeBorder(isDark ? Self.rgb(0.15, 0.17, 0.15) : .white, lineWidth: 1)
                    }
                    .offset(x: 2, y: 1)
            }
        }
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
        let insetRect = rect.insetBy(dx: insetAmount, dy: insetAmount)
        let rad = max(1, cornerRadius - insetAmount * 0.5)
        let fold = max(2, foldSize - insetAmount * 0.5)
        var path = Path()
        path.move(to: CGPoint(x: insetRect.minX + rad, y: insetRect.minY))
        path.addLine(to: CGPoint(x: insetRect.maxX - fold, y: insetRect.minY))
        path.addLine(to: CGPoint(x: insetRect.maxX, y: insetRect.minY + fold))
        path.addLine(to: CGPoint(x: insetRect.maxX, y: insetRect.maxY - rad))
        path.addQuadCurve(
            to: CGPoint(x: insetRect.maxX - rad, y: insetRect.maxY),
            control: CGPoint(x: insetRect.maxX, y: insetRect.maxY)
        )
        path.addLine(to: CGPoint(x: insetRect.minX + rad, y: insetRect.maxY))
        path.addQuadCurve(
            to: CGPoint(x: insetRect.minX, y: insetRect.maxY - rad),
            control: CGPoint(x: insetRect.minX, y: insetRect.maxY)
        )
        path.addLine(to: CGPoint(x: insetRect.minX, y: insetRect.minY + rad))
        path.addQuadCurve(
            to: CGPoint(x: insetRect.minX + rad, y: insetRect.minY),
            control: CGPoint(x: insetRect.minX, y: insetRect.minY)
        )
        path.closeSubpath()
        return path
    }
}
