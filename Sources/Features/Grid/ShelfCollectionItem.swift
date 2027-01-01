// SPDX-License-Identifier: MIT
import AppKit
import SwiftUI

/// Container view for a pooled `ShelfCollectionItem`: accepts first mouse inside non-activating panels, never clips
/// the `-6 pt` card lift or drop shadow, and stays transparent to the Accessibility tree so VoiceOver and XCUITest
/// reach `ClipboardCard` directly without extra unnamed groups.
@MainActor
final class ShelfCardItemContainerView: NSView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = false
        setAccessibilityElement(false)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        nil
    }

    override func acceptsFirstMouse(for _: NSEvent?) -> Bool {
        true
    }

    override func isAccessibilityElement() -> Bool {
        false
    }
}

/// Pooled `NSCollectionViewItem` hosting a single `SafeHostingView(pesto:)` across its entire lifetime (P2-2).
/// Recycling updates `@Observable ShelfCardCellModel` in place so SwiftUI never leaks `AttributeGraph` nodes across
/// 5,000+ clips.
@MainActor
final class ShelfCollectionItem: NSCollectionViewItem {
    static let reuseIdentifier = NSUserInterfaceItemIdentifier("ShelfCardItem")

    private(set) var cellModel: ShelfCardCellModel?
    private var hostingView: SafeHostingView?

    override func loadView() {
        view = ShelfCardItemContainerView()
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        cellModel?.clear()
    }

    func configure(with config: ShelfCardCellModel.Configuration, shared: ShelfCardSharedContext) {
        if let cellModel, cellModel.shared === shared {
            cellModel.apply(config)
            return
        }
        let model = ShelfCardCellModel(shared: shared)
        model.apply(config)
        cellModel = model

        if let existing = hostingView {
            existing.setPestoRoot(ShelfCardCellRoot(model: model))
        } else {
            let hosting = SafeHostingView(pesto: ShelfCardCellRoot(model: model))
            hosting.allowsFirstMouse = true
            hosting.hidesAccessibilityContainer = true
            hosting.focusRingType = .none
            hosting.autoresizingMask = [.width, .height]
            hosting.frame = view.bounds
            hosting.wantsLayer = true
            hosting.layer?.masksToBounds = false
            hosting.setAccessibilityElement(false)
            view.addSubview(hosting)
            hostingView = hosting
        }
    }

    func clear() {
        cellModel?.clear()
    }
}
