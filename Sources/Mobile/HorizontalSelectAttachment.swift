// SPDX-License-Identifier: MIT
import SwiftUI
import UIKit

struct HorizontalSelectAttachment: UIViewRepresentable {
    let isEnabled: Bool
    let itemCount: Int
    let columns: Int
    let cardWidth: CGFloat
    let cardHeight: CGFloat
    let visibleIDs: [UUID]
    let library: LibraryModel

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context _: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        let coordinator = context.coordinator
        coordinator.gridView = uiView
        coordinator.isEnabled = isEnabled
        coordinator.itemCount = itemCount
        coordinator.columns = columns
        coordinator.cardWidth = cardWidth
        coordinator.cardHeight = cardHeight
        coordinator.visibleIDs = visibleIDs
        coordinator.library = library
        coordinator.attachIfNeeded(from: uiView)
        coordinator.panGesture?.isEnabled = isEnabled
        if !isEnabled {
            coordinator.reset()
        }
    }

    static func dismantleUIView(_: UIView, coordinator: Coordinator) {
        coordinator.stopAutoScroll()
        if let pan = coordinator.panGesture, let scrollView = coordinator.attachedScrollView {
            scrollView.removeGestureRecognizer(pan)
        }
        coordinator.panGesture = nil
        coordinator.attachedScrollView = nil
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        weak var gridView: UIView?
        weak var attachedScrollView: UIScrollView?
        var panGesture: UIPanGestureRecognizer?
        var isEnabled = false
        var itemCount = 0
        var columns = 2
        var cardWidth: CGFloat = 0
        var cardHeight: CGFloat = 0
        var visibleIDs: [UUID] = []
        weak var library: LibraryModel?

        private var anchorIndex: Int?
        private var lastAppliedIndex: Int?
        private var baseSelection: Set<UUID> = []
        private var selecting = true
        private let feedback = UISelectionFeedbackGenerator()
        private var displayLink: CADisplayLink?
        private var lastTickTimestamp: CFTimeInterval?
        private var lastViewportPoint: CGPoint?
        private var currentAutoScrollVelocity: CGFloat = 0

        func attachIfNeeded(from view: UIView) {
            guard attachedScrollView == nil else { return }
            var current = view.superview
            while let candidate = current {
                if let scrollView = candidate as? UIScrollView {
                    let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
                    pan.delegate = self
                    pan.maximumNumberOfTouches = 1
                    pan.cancelsTouchesInView = false
                    scrollView.addGestureRecognizer(pan)
                    attachedScrollView = scrollView
                    panGesture = pan
                    return
                }
                current = candidate.superview
            }
            Task { @MainActor [weak self, weak view] in
                await Task.yield()
                guard let self, let view, self.attachedScrollView == nil else { return }
                self.attachIfNeeded(from: view)
            }
        }

        func reset() {
            stopAutoScroll()
            lastViewportPoint = nil
            anchorIndex = nil
            lastAppliedIndex = nil
            baseSelection = []
        }

        func stopAutoScroll() {
            displayLink?.invalidate()
            displayLink = nil
            lastTickTimestamp = nil
            currentAutoScrollVelocity = 0
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard isEnabled, let pan = gestureRecognizer as? UIPanGestureRecognizer,
                  let gridView else { return false }
            let velocity = pan.velocity(in: gridView)
            guard abs(velocity.x) > abs(velocity.y) * 1.5, abs(velocity.x) > 20 else { return false }
            let point = pan.location(in: gridView)
            return CardGridLayout.cardIndex(
                at: point,
                itemCount: itemCount,
                columns: columns,
                cardWidth: cardWidth,
                cardHeight: cardHeight
            ) != nil
        }

        func gestureRecognizer(
            _: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith _: UIGestureRecognizer
        )
        -> Bool {
            false
        }

        @objc
        private func handlePan(_ pan: UIPanGestureRecognizer) {
            guard isEnabled, let gridView, let library else {
                reset()
                return
            }
            let point = pan.location(in: gridView)
            switch pan.state {
            case .began:
                guard let startIndex = CardGridLayout.cardIndex(
                    at: point,
                    itemCount: itemCount,
                    columns: columns,
                    cardWidth: cardWidth,
                    cardHeight: cardHeight
                ), visibleIDs.indices.contains(startIndex) else {
                    reset()
                    return
                }
                anchorIndex = startIndex
                lastAppliedIndex = startIndex
                baseSelection = library.selectedClipIDs
                selecting = !baseSelection.contains(visibleIDs[startIndex])
                feedback.prepare()
                library.applyDragSelection(
                    fromIndex: startIndex,
                    toIndex: startIndex,
                    in: visibleIDs,
                    baseSelection: baseSelection,
                    selecting: selecting
                )
                feedback.selectionChanged()
                updateAutoScroll(for: pan)

            case .changed:
                updateAutoScroll(for: pan)
                guard let anchor = anchorIndex else { return }
                applySelection(at: point, anchor: anchor, in: library)

            case .ended, .cancelled, .failed:
                reset()

            default:
                break
            }
        }

        private func applySelection(at gridPoint: CGPoint, anchor: Int, in library: LibraryModel) {
            guard let currentIndex = CardGridLayout.cardIndex(
                at: gridPoint,
                itemCount: itemCount,
                columns: columns,
                cardWidth: cardWidth,
                cardHeight: cardHeight,
                allowsGutter: true
            ), currentIndex != lastAppliedIndex else { return }
            lastAppliedIndex = currentIndex
            library.applyDragSelection(
                fromIndex: anchor,
                toIndex: currentIndex,
                in: visibleIDs,
                baseSelection: baseSelection,
                selecting: selecting
            )
            feedback.selectionChanged()
        }

        private func updateAutoScroll(for pan: UIPanGestureRecognizer) {
            guard let scrollView = attachedScrollView,
                  let viewportView = scrollView.superview else
            {
                stopAutoScroll()
                return
            }
            let touchPoint = pan.location(in: viewportView)
            lastViewportPoint = touchPoint
            let visibleMinY = scrollView.frame.minY + scrollView.adjustedContentInset.top
            let visibleMaxY = scrollView.frame.maxY - scrollView.adjustedContentInset.bottom
            let velocity = CardGridLayout.edgeAutoScrollVelocity(
                touchY: touchPoint.y,
                visibleMinY: visibleMinY,
                visibleMaxY: visibleMaxY
            )
            currentAutoScrollVelocity = velocity
            guard velocity != 0 else {
                stopAutoScroll()
                return
            }
            if displayLink == nil {
                lastTickTimestamp = nil
                let link = CADisplayLink(target: self, selector: #selector(handleAutoScrollTick(_:)))
                link.add(to: .main, forMode: .common)
                displayLink = link
            }
        }

        @objc
        private func handleAutoScrollTick(_ link: CADisplayLink) {
            guard isEnabled,
                  let anchor = anchorIndex,
                  let scrollView = attachedScrollView,
                  let viewportView = scrollView.superview,
                  let gridView,
                  let library,
                  let viewportPoint = lastViewportPoint,
                  currentAutoScrollVelocity != 0 else
            {
                stopAutoScroll()
                return
            }
            let dt: CGFloat = if let previous = lastTickTimestamp {
                min(1.0 / 20.0, max(0, CGFloat(link.timestamp - previous)))
            } else {
                1.0 / 60.0
            }
            lastTickTimestamp = link.timestamp

            let minY = -scrollView.adjustedContentInset.top
            let maxY = max(
                minY,
                scrollView.contentSize.height - scrollView.bounds.height + scrollView.adjustedContentInset.bottom
            )
            let nextY = min(max(scrollView.contentOffset.y + currentAutoScrollVelocity * dt, minY), maxY)
            guard abs(nextY - scrollView.contentOffset.y) >= 0.25 else {
                stopAutoScroll()
                return
            }
            scrollView.contentOffset.y = nextY
            let gridPoint = gridView.convert(viewportPoint, from: viewportView)
            applySelection(at: gridPoint, anchor: anchor, in: library)
        }
    }
}
