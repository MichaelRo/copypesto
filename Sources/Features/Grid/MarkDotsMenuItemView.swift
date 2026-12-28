// SPDX-License-Identifier: MIT
import AppKit
import PestoCore

/// Finder-style inline Color dot row for the native card `NSMenu` (M6).
/// Expands dynamically with menu width, honors RTL layout direction, supports both sticky click and press-drag-release
/// right-click tracking, and auto-falls back to the accessible `Color` submenu for VoiceOver, Differentiate Without
/// Color, or keyboard (`⌘K`) menu opening.
@MainActor
final class MarkDotsMenuItemView: NSView {
    private static let minWidth: CGFloat = 232
    private static let rowHeight: CGFloat = 46
    private static let horizontalInset: CGFloat = 14
    private static let dotSize: CGFloat = 16

    private let currentMark: ClipMark?
    private let onSelect: (ClipMark?) -> Void
    private let headerLabel = NSTextField(labelWithString: String(localized: "Color"))
    private let hoverLabel = NSTextField(labelWithString: "")
    private var dotButtons: [(mark: ClipMark, button: MarkDotButton)] = []
    private var hoveredMark: ClipMark?

    init(currentMark: ClipMark?, onSelect: @escaping (ClipMark?) -> Void) {
        self.currentMark = currentMark
        self.onSelect = onSelect
        super.init(frame: NSRect(x: 0, y: 0, width: Self.minWidth, height: Self.rowHeight))
        autoresizingMask = [.width]
        setupViews()
        updateHoverLabel()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: Self.minWidth, height: Self.rowHeight)
    }

    override func layout() {
        super.layout()
        let width = max(bounds.width, Self.minWidth)
        let isRTL = userInterfaceLayoutDirection == .rightToLeft
        let contentWidth = width - (Self.horizontalInset * 2)
        let headerWidth: CGFloat = 80
        let hoverWidth = max(0, contentWidth - headerWidth - 6)

        if isRTL {
            headerLabel.alignment = .right
            hoverLabel.alignment = .left
            headerLabel.frame = NSRect(
                x: width - Self.horizontalInset - headerWidth,
                y: 26,
                width: headerWidth,
                height: 14
            )
            hoverLabel.frame = NSRect(x: Self.horizontalInset, y: 26, width: hoverWidth, height: 14)
        } else {
            headerLabel.alignment = .left
            hoverLabel.alignment = .right
            headerLabel.frame = NSRect(x: Self.horizontalInset, y: 26, width: headerWidth, height: 14)
            hoverLabel.frame = NSRect(x: Self.horizontalInset + headerWidth + 6, y: 26, width: hoverWidth, height: 14)
        }

        let count = CGFloat(dotButtons.count)
        let step = count > 1 ? (contentWidth - Self.dotSize) / (count - 1) : 0
        for (index, entry) in dotButtons.enumerated() {
            let visualIndex = isRTL ? (dotButtons.count - 1 - index) : index
            let x = Self.horizontalInset + CGFloat(visualIndex) * step
            entry.button.frame = NSRect(x: x, y: 6, width: Self.dotSize, height: Self.dotSize)
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas {
            removeTrackingArea(area)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
    }

    override func mouseMoved(with event: NSEvent) {
        updateHover(at: event.locationInWindow)
    }

    override func mouseDragged(with event: NSEvent) {
        updateHover(at: event.locationInWindow)
    }

    override func rightMouseDragged(with event: NSEvent) {
        updateHover(at: event.locationInWindow)
    }

    override func mouseUp(with event: NSEvent) {
        if let hit = mark(atWindowPoint: event.locationInWindow) {
            choose(hit)
        }
    }

    override func rightMouseUp(with event: NSEvent) {
        if let hit = mark(atWindowPoint: event.locationInWindow) {
            choose(hit)
        }
    }

    override func mouseExited(with _: NSEvent) {
        setHoveredMark(nil)
    }

    private func updateHover(at windowPoint: NSPoint) {
        setHoveredMark(mark(atWindowPoint: windowPoint))
    }

    private func mark(atWindowPoint windowPoint: NSPoint) -> ClipMark? {
        let point = convert(windowPoint, from: nil)
        return dotButtons.first { $0.button.frame.insetBy(dx: -3, dy: -4).contains(point) }?.mark
    }

    private func setHoveredMark(_ mark: ClipMark?) {
        guard mark != hoveredMark else { return }
        hoveredMark = mark
        for entry in dotButtons {
            entry.button.isHovered = (entry.mark == mark)
        }
        updateHoverLabel()
    }

    private func setupViews() {
        headerLabel.font = .systemFont(ofSize: 11, weight: .semibold)
        headerLabel.textColor = .secondaryLabelColor
        addSubview(headerLabel)

        hoverLabel.font = .systemFont(ofSize: 11, weight: .regular)
        hoverLabel.textColor = .secondaryLabelColor
        hoverLabel.lineBreakMode = .byTruncatingTail
        addSubview(hoverLabel)

        for mark in ClipMark.allCases {
            let button = MarkDotButton(mark: mark, isSelected: currentMark == mark) { [weak self] chosen in
                self?.choose(chosen)
            }
            addSubview(button)
            dotButtons.append((mark, button))
        }
        needsLayout = true
    }

    private func updateHoverLabel() {
        if let hovered = hoveredMark {
            let name = hovered.name ?? hovered.rawValue
            hoverLabel.stringValue = hovered == currentMark
                ? String(localized: "Remove \(name)")
                : name
        } else if let current = currentMark {
            hoverLabel.stringValue = current.name ?? current.rawValue
        } else {
            hoverLabel.stringValue = ""
        }
    }

    private func choose(_ mark: ClipMark) {
        enclosingMenuItem?.menu?.cancelTracking()
        onSelect(mark)
    }
}

@MainActor
private final class MarkDotButton: NSButton {
    let mark: ClipMark
    let isMarkSelected: Bool
    var isHovered = false {
        didSet { needsDisplay = true }
    }

    private let onClick: (ClipMark) -> Void

    init(mark: ClipMark, isSelected: Bool, onClick: @escaping (ClipMark) -> Void) {
        self.mark = mark
        self.isMarkSelected = isSelected
        self.onClick = onClick
        super.init(frame: .zero)
        isBordered = false
        title = ""
        target = self
        action = #selector(pressed)
        setAccessibilityTitle(mark.name ?? mark.rawValue)
        setAccessibilityIdentifier("mark-dot-\(mark.rawValue)")
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func draw(_: NSRect) {
        let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let increaseContrast = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
        let inset: CGFloat = isHovered ? 1 : 2
        let circleRect = bounds.insetBy(dx: inset, dy: inset)
        let circle = NSBezierPath(ovalIn: circleRect)

        if let fill = Self.nsColor(ClipMarkStyle.hex(mark, dark: dark)) {
            fill.setFill()
            circle.fill()
        }
        if increaseContrast || ClipMarkStyle.needsStroke(mark, dark: dark) {
            let strokeColor = increaseContrast
                ? NSColor.labelColor.withAlphaComponent(0.75)
                : (Self.nsColor(ClipMarkStyle.strokeHex) ?? NSColor.labelColor.withAlphaComponent(0.3))
            strokeColor.setStroke()
            circle.lineWidth = increaseContrast ? 1.25 : 1
            circle.stroke()
        }
        if isHovered {
            let ring = NSBezierPath(ovalIn: bounds.insetBy(dx: 0.5, dy: 0.5))
            NSColor.labelColor.withAlphaComponent(increaseContrast ? 0.9 : 0.65).setStroke()
            ring.lineWidth = increaseContrast ? 1.5 : 1
            ring.stroke()
        }
        if isMarkSelected {
            let inner = NSBezierPath(ovalIn: bounds.insetBy(dx: 5, dy: 5))
            let hex = ClipMarkStyle.hex(mark, dark: dark)
            let isLight = hex.flatMap(HexColorParser.parse).map {
                0.299 * $0.red + 0.587 * $0.green + 0.114 * $0.blue > 0.65
            } ?? false
            let dotInk: NSColor = isLight ? .black.withAlphaComponent(0.75) : .white
            dotInk.setFill()
            inner.fill()
        }
    }

    @objc
    private func pressed() {
        onClick(mark)
    }

    private static func nsColor(_ hex: String?) -> NSColor? {
        guard let parsed = hex.flatMap(HexColorParser.parse) else { return nil }
        return NSColor(
            srgbRed: CGFloat(parsed.red), green: CGFloat(parsed.green), blue: CGFloat(parsed.blue), alpha: 1
        )
    }
}
