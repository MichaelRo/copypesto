// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import SwiftUI

struct KeyboardNavigationWrapper<Content: View>: View {
    var host: GridHost = .shelf
    @Binding var focusedIndex: Int
    let itemCount: Int
    var isSearchActive: Bool = false
    var isOverlayVisible: Bool = false
    var isEditingCollection: Bool = false
    var isConfirming: Bool = false
    var isLocked: Bool = false
    var onEscape: (() -> Void)?
    var onDismissShelf: (() -> Void)?
    var onReturn: (() -> Void)?
    var onSpace: (() -> Void)?
    var onCharacterTyped: ((String) -> Void)?
    var onBackspaceInSearch: (() -> Void)?
    var onEscapeFromSearch: (() -> Void)?
    var onArrowKey: ((Bool) -> Void)?
    /// End goes to the last clip there is, and only so many of them are laid out (`itemCount`).
    var onLast: () -> Void
    var onPrevPinboard: (() -> Void)?
    var onNextPinboard: (() -> Void)?
    var onPrevAppChip: (() -> Void)?
    var onNextAppChip: (() -> Void)?
    var onDelete: (() -> Void)?
    var onSelectAll: (() -> Void)?
    var onReturnFromSearch: (() -> Void)?
    var onReturnPlainFromSearch: (() -> Void)?
    var onOptionReturnFromSearch: (() -> Void)?
    var cardSpan: CGFloat = 0
    var onOpenSettings: (() -> Void)?
    var onNewCollection: (() -> Void)?
    var onPasteAllSelected: (() -> Void)?
    var onPasteSelectedOneByOne: (() -> Void)?
    var onUndo: (() -> Void)?
    var onRedo: (() -> Void)?
    var searchTextIsEmpty: (() -> Bool)?
    var hasActiveSearchFilters: (() -> Bool)?
    var searchText: (() -> String)?
    var onPasteNth: ((Int) -> Void)?
    var onShowActions: (() -> Void)?
    var onCopy: (() -> Void)?
    var onAskFromSearch: (() -> Void)?
    var onShowHidden: (() -> Void)?
    var onShowDetails: (() -> Void)?
    var onConfirm: (() -> Void)?
    var onCancelConfirmation: (() -> Void)?
    var onSearch: (() -> Void)?
    var onSaveImage: (() -> Bool)?
    var onQuickLook: (() -> Void)?
    var onQuickLookKey: ((NSEvent) -> Bool)?
    var onReturnPlain: (() -> Void)?
    @ViewBuilder let content: () -> Content

    @State private var coordinator = KeyNavCoordinator()
    @Environment(AppState.self) private var appState: AppState
    @Environment(\.layoutDirection) private var layoutDirection

    var body: some View {
        content()
            .background(HostWindowReader { coordinator.hostWindow = $0 })
            .onAppear {
                refreshCoordinator()
                coordinator.start()
            }
            .onDisappear { coordinator.stop() }
            .onChange(of: isSearchActive) { _, active in coordinator.isSearchActive = active }
            .onChange(of: isOverlayVisible) { _, visible in coordinator.isOverlayVisible = visible }
            .onChange(of: isEditingCollection) { _, editing in coordinator.isEditingCollection = editing }
            .onChange(of: isConfirming) { _, confirming in coordinator.isConfirming = confirming }
            .onChange(of: isLocked) { _, locked in coordinator.isLocked = locked }
            .onChange(of: itemCount) { _, _ in refreshCoordinator() }
    }

    private func bindMovement() {
        let binding = $focusedIndex
        let count = itemCount
        let arrowKey = onArrowKey
        func move(_ coordinator: KeyNavCoordinator?, to target: (Int) -> Int) {
            guard count > 0 else { return }
            binding.wrappedValue = target(binding.wrappedValue)
            arrowKey?(coordinator?.isCurrentEventRepeat ?? false)
        }
        coordinator.onLeft = { [weak coordinator] in move(coordinator) { max(0, $0 - 1) } }
        coordinator.onRight = { [weak coordinator] in move(coordinator) { min(count - 1, $0 + 1) } }
        coordinator.cardSpan = cardSpan
        coordinator.usesRightToLeft = layoutDirection == .rightToLeft
        coordinator.onPage = { [weak coordinator] pages in
            move(coordinator) { min(max(0, $0 + pages), count - 1) }
        }
        coordinator.onFirst = { [weak coordinator] in move(coordinator) { _ in 0 } }
        coordinator.onLast = onLast
    }

    private func bindFilterChips() {
        coordinator.decodePopoverKeys = { [appState] in appState.decodePopoverKeys }
        coordinator.onFilterChipMove = { [appState] delta in
            appState.moveFilterChipCursor(by: delta)
        }
        coordinator.onFilterChipToggle = { [appState] in
            appState.toggleFilterChipAtCursor()
        }
        coordinator.onFilterChipRelease = { [appState] in
            appState.releaseFilterChipCursor()
        }
        coordinator.isCustomDateRangeOpen = { [appState] in
            appState.showsCustomDateRange
        }
        coordinator.onCustomDateRangeDismiss = { [appState] in
            guard appState.showsCustomDateRange else { return false }
            appState.showsCustomDateRange = false
            return true
        }
        coordinator.onTokenAutocompleteKey = { [appState, host] keyCode in
            appState.handleTokenAutocompleteKey[host]?(keyCode) == true
        }
    }

    private func refreshCoordinator() {
        coordinator.hostKind = host
        coordinator.isSearchActive = isSearchActive
        coordinator.isOverlayVisible = isOverlayVisible
        coordinator.isEditingCollection = isEditingCollection
        coordinator.isConfirming = isConfirming
        coordinator.isLocked = isLocked
        bindMovement()
        coordinator.onEscape = onEscape
        coordinator.onDismissShelf = onDismissShelf
        coordinator.onReturn = onReturn
        coordinator.onSpace = onSpace
        coordinator.onCharacterTyped = onCharacterTyped
        coordinator.onBackspaceInSearch = onBackspaceInSearch
        coordinator.onEscapeFromSearch = onEscapeFromSearch
        coordinator.onPrevPinboard = onPrevPinboard
        coordinator.onNextPinboard = onNextPinboard
        coordinator.onPrevAppChip = onPrevAppChip
        coordinator.onNextAppChip = onNextAppChip
        coordinator.onDelete = onDelete
        coordinator.onSelectAll = onSelectAll
        coordinator.onReturnFromSearch = onReturnFromSearch
        coordinator.onReturnPlainFromSearch = onReturnPlainFromSearch
        coordinator.onOptionReturnFromSearch = onOptionReturnFromSearch
        coordinator.onUnlock = { [appState] in Task { await appState.performBiometricUnlock() } }
        coordinator.onOpenSettings = onOpenSettings
        coordinator.onNewCollection = onNewCollection
        coordinator.onPasteAllSelected = onPasteAllSelected
        coordinator.onPasteSelectedOneByOne = onPasteSelectedOneByOne
        coordinator.onUndo = onUndo
        coordinator.onRedo = onRedo
        coordinator.searchTextIsEmpty = searchTextIsEmpty
        coordinator.hasActiveSearchFilters = hasActiveSearchFilters
        coordinator.searchText = searchText
        coordinator.onPasteNth = onPasteNth
        coordinator.onShowActions = onShowActions
        coordinator.onCopy = onCopy
        coordinator.onAskFromSearch = onAskFromSearch
        coordinator.onShowHidden = onShowHidden
        coordinator.onShowDetails = onShowDetails
        coordinator.onConfirm = onConfirm
        coordinator.onCancelConfirmation = onCancelConfirmation
        coordinator.onSearch = onSearch
        coordinator.onSaveImage = onSaveImage
        coordinator.onQuickLook = onQuickLook
        coordinator.onQuickLookKey = onQuickLookKey
        coordinator.onReturnPlain = onReturnPlain
        bindFilterChips()
    }
}
