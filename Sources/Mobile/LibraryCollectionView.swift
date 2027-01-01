// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI
import UIKit

/// Pure layout factory building `UICollectionViewCompositionalLayout` sections using `CardGridLayout` and `CardMetrics`
/// so column count, card width, and accessibility-capped height stay identical across all iPhone and iPad sizes (P2-1).
enum LibraryCollectionLayout {
    struct Metrics: Equatable {
        let columns: Int
        let cardWidth: CGFloat
        let compactHeight: CGFloat?
        let cardHeight: CGFloat
    }

    @MainActor
    static func metrics(forContainerWidth containerWidth: CGFloat, typeSize: DynamicTypeSize) -> Metrics {
        let rowWidth = max(0, containerWidth - CardGridLayout.margin * 2)
        let columns = CardGridLayout.columnCount(
            width: rowWidth,
            isAccessibilitySize: typeSize.isAccessibilitySize,
            isNarrowExtraLarge: typeSize >= .xxxLarge
        )
        let cardWidth = CardGridLayout.cardWidth(rowWidth: rowWidth, columns: columns)
        let compactHeight = CardMetrics.compactLibraryHeight(width: cardWidth, typeSize: typeSize)
        let cardHeight = compactHeight ?? CardGridLayout.cardHeight(forWidth: cardWidth)
        return Metrics(columns: columns, cardWidth: cardWidth, compactHeight: compactHeight, cardHeight: cardHeight)
    }

    @MainActor
    static func makeLayout(
        typeSizeProvider: @escaping @MainActor () -> DynamicTypeSize
    )
    -> UICollectionViewCompositionalLayout {
        let config = UICollectionViewCompositionalLayoutConfiguration()
        config.scrollDirection = .vertical
        return UICollectionViewCompositionalLayout(sectionProvider: { _, environment in
            let availableWidth = environment.container.effectiveContentSize.width
            let resolved = metrics(forContainerWidth: availableWidth, typeSize: typeSizeProvider())
            let itemHeight = max(1, resolved.cardHeight)
            let itemSize = NSCollectionLayoutSize(
                widthDimension: .fractionalWidth(1.0 / CGFloat(max(1, resolved.columns))),
                heightDimension: .absolute(itemHeight)
            )
            let item = NSCollectionLayoutItem(layoutSize: itemSize)
            let groupSize = NSCollectionLayoutSize(
                widthDimension: .fractionalWidth(1.0),
                heightDimension: .absolute(itemHeight)
            )
            let group = NSCollectionLayoutGroup.horizontal(
                layoutSize: groupSize,
                repeatingSubitem: item,
                count: max(1, resolved.columns)
            )
            group.interItemSpacing = .fixed(CardGridLayout.spacing)
            let section = NSCollectionLayoutSection(group: group)
            section.interGroupSpacing = CardGridLayout.spacing
            section.contentInsets = NSDirectionalEdgeInsets(
                top: 8,
                leading: CardGridLayout.margin,
                bottom: 32,
                trailing: CardGridLayout.margin
            )
            return section
        }, configuration: config)
    }
}

/// Custom `UICollectionView` backing the iOS/iPadOS clip library with recycled `UIHostingConfiguration` cells, vertical
/// locking (never scrolling sideways), and hardware keyboard navigation support.
final class LibraryClipCollectionView: UICollectionView {
    var onLayoutWidthChange: ((CGFloat) -> Void)?
    var onKeyPressEvent: ((UIKey) -> Bool)?
    private var lastReportedEffectiveWidth: CGFloat = 0
    private var layoutNotifyTask: Task<Void, Never>?

    override func layoutSubviews() {
        super.layoutSubviews()
        notifyEffectiveWidthIfChanged()
    }

    override func adjustedContentInsetDidChange() {
        super.adjustedContentInsetDidChange()
        notifyEffectiveWidthIfChanged()
    }

    func clearBottomBar(ofHeight height: CGFloat) {
        guard contentInset.bottom != height else { return }
        contentInset.bottom = height
        verticalScrollIndicatorInsets.bottom = height
    }

    func cancelPendingLayoutNotifications() {
        layoutNotifyTask?.cancel()
        layoutNotifyTask = nil
    }

    private func notifyEffectiveWidthIfChanged() {
        let effectiveWidth = bounds.width - adjustedContentInset.left - adjustedContentInset.right
        guard effectiveWidth > 0, abs(effectiveWidth - lastReportedEffectiveWidth) >= 0.5 else { return }
        lastReportedEffectiveWidth = effectiveWidth
        layoutNotifyTask?.cancel()
        layoutNotifyTask = Task { @MainActor [weak self] in
            guard let self, !Task.isCancelled else { return }
            self.onLayoutWidthChange?(effectiveWidth)
        }
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        for press in presses {
            if let key = press.key, onKeyPressEvent?(key) == true {
                return
            }
        }
        super.pressesBegan(presses, with: event)
    }
}

/// Pooled cell hosting one `LibraryCardCellRoot` via `UIHostingConfiguration`, clearing all clip references on reuse.
final class LibraryGridCell: UICollectionViewCell {
    let cellState = LibraryCellState()
    private var hasConfiguredHost = false

    override var canBecomeFocused: Bool {
        cellState.item != nil
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        contentView.backgroundColor = .clear
        focusEffect = nil
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    func configureHostIfNeeded(shared: LibraryCellSharedContext) {
        guard !hasConfiguredHost else { return }
        hasConfiguredHost = true
        contentConfiguration = UIHostingConfiguration {
            LibraryCardCellRoot(cellState: cellState, shared: shared)
        }
        .margins(.all, 0)
        .background(.clear)
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        cellState.clear()
    }
}

/// `UIViewRepresentable` bridging `LibraryGrid` to a recycled `UICollectionView` (`UICollectionViewDiffableDataSource`
/// + `UICollectionViewDataSourcePrefetching` + native `UICollectionViewDropDelegate` + pull-to-refresh).
struct LibraryCollectionView: UIViewRepresentable {
    struct Configuration {
        let ids: [UUID]
        let indexByID: [UUID: Int]
        var listingVersion: UInt64 = 0
        let animatesChange: Bool
        let suppressNextMoveAnimation: Bool
        let displayedScope: LibraryScope
        let reorderableCollectionID: UUID?
        let badgesByID: [UUID: CardCollectionBadge]
        let nsfwMode: NSFWMode
        let appearance: ClipCard.Appearance
        let minute: Date
        let collections: [Pinboard]
        let focusedClip: UUID?
        let scrollToTopToken: Int
        let scrollToTopRequest: Int
        /// UIKit gets the system's safe area but not what SwiftUI's `safeAreaInset` adds to it.
        var bottomBarHeight: CGFloat = 0
        let typeSize: DynamicTypeSize
        let layoutDirection: LayoutDirection
        let scenePhase: ScenePhase
        let environment: LibraryCellSharedContext.EnvironmentSnapshot
        let store: HistoryStore
        let appState: MobileAppState
        let library: LibraryModel
        let reorderDrop: ReorderDropState
        let onRefresh: @MainActor () async -> Void
        let onFocusChange: @MainActor (UUID?) -> Void
        let onCopyFocused: @MainActor (UUID) -> Void
        let onOpenFocused: @MainActor (UUID) -> Void
    }

    let config: Configuration

    func makeCoordinator() -> LibraryCollectionCoordinator {
        LibraryCollectionCoordinator(config: config)
    }

    func makeUIView(context: Context) -> LibraryClipCollectionView {
        context.coordinator.makeCollectionView()
    }

    func updateUIView(_ collectionView: LibraryClipCollectionView, context: Context) {
        context.coordinator.update(collectionView: collectionView, config: config)
    }

    static func dismantleUIView(
        _ collectionView: LibraryClipCollectionView,
        coordinator: LibraryCollectionCoordinator
    ) {
        coordinator.teardown(collectionView: collectionView)
    }
}
