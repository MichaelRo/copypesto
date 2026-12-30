// SPDX-License-Identifier: MIT
import PestoExtensionCore
import PestoMobileUI
import SwiftUI
import UIKit

/// The keyboard as a small Pesto shelf (ADR 0022): chips on top like the Mac shelf's (a search kept by Done,
/// then Recent, Pinned, Snippets and the chosen collections), the clips as cards in a row that scrolls sideways (one
/// or two rows on iPhone, one on iPad), or the numbers pad, above Globe, 123, Search, Space, Return and Delete. The
/// search key opens `KeyboardSearchPage` (ADR 0022); its Done keeps a query's matches on the shelf (ADR 0022).
struct KeyboardRootView: View {
    let model: KeyboardModel
    let keys: KeyboardKeys
    weak var controller: UIInputViewController?

    private enum LoadingStage {
        case quiet
        case paperCards
        case delayedSpinner
    }

    fileprivate struct ShownIdentity: Hashable {
        let chip: KeyboardMenu.Chip?
        let filterTitle: String?
    }

    @State var pendingSnippet: KeyboardPendingSnippet?
    @State private var showsPad = false
    @State private var showsSettings = false
    @State private var chip: KeyboardMenu.Chip?
    @State private var feedback: (id: UUID, kind: KeyboardClipKey.Feedback)?
    @State private var feedbackTask: Task<Void, Never>?
    @State var isScreenCaptured = false
    @State private var loadingStage: LoadingStage = .quiet
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private var keyboardColorScheme: ColorScheme {
        model.appearanceIsDark.map { $0 ? .dark : .light } ?? colorScheme
    }

    private var activeTheme: WidgetSnapshot.Theme {
        model.isLoadingClips ? model.loadingTheme : model.menu.accent
    }

    private var resolvedAccent: Color {
        Color(hex: activeTheme.accent(dark: keyboardColorScheme == .dark)) ?? BrandAccent.color
    }

    private var resolvedAccentLabel: Color {
        let hex = activeTheme.accent(dark: keyboardColorScheme == .dark)
        return Color(hex: ContrastRatio.labelHex(onFill: hex)) ?? .white
    }

    var hidesForCapture: Bool {
        isScreenCaptured && model.menu.hidesWhileCaptured && model.menu.state == .ready
    }

    private var resolvedSurface: Color {
        Color(hex: activeTheme.ground(dark: keyboardColorScheme == .dark)) ?? .opaqueSurface
    }

    var body: some View {
        ZStack {
            Group {
                if let pendingSnippet {
                    KeyboardSnippetFillPage(
                        entry: pendingSnippet.entry, plan: pendingSnippet.plan, cancel: closeSnippetFill,
                        insert: { fills in finishSnippetFill(pendingSnippet, fills: fills) }
                    )
                } else if model.isSearching {
                    KeyboardSearchPage(
                        model: model, globe: model.showsGlobeKey ? GlobeKey(controller: controller) : nil,
                        pick: { entry, longPress in
                            setSearching(false)
                            if entry.kind == .image {
                                copyPicture(entry)
                            } else {
                                insert(entry, longPress: longPress)
                            }
                        },
                        pickRecognizedText: { entry, text in
                            setSearching(false)
                            insertRecognizedText(text, for: entry)
                        },
                        close: finishSearch
                    )
                } else if showsSettings {
                    KeyboardSettingsPanel(
                        size: model.keyboardSize,
                        sample: shown,
                        chipTitles: model.menu.chips.map(\.title),
                        theme: model.menu.accent,
                        appIcons: model.menu.appIcons,
                        setSize: setKeyboardSize,
                        openSettings: keys.openURL.map { open in { open(AppLink.url(for: .keyboardSettings)) } },
                        close: { showsSettings = false }
                    )
                } else {
                    VStack(spacing: 6) {
                        if !showsPad {
                            if model.menu.state == .ready {
                                chipRow
                            } else if model.isLoadingClips {
                                loadingChipSlot
                            }
                        }
                        content
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        bottomRow
                    }
                }
            }
            .blur(radius: hidesForCapture ? 16 : 0)
            .allowsHitTesting(!hidesForCapture)
            .accessibilityHidden(hidesForCapture)

            if hidesForCapture {
                VStack(spacing: 4) {
                    Image(systemName: "eye.slash.fill")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    note("Clips are hidden while the screen is recorded or shared.")
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, KeyboardLayout.rootVerticalPadding)
        .background {
            ZStack {
                KeyboardChrome.backdrop(
                    surface: resolvedSurface,
                    dark: keyboardColorScheme == .dark,
                    reduceTransparency: reduceTransparency
                )
                .ignoresSafeArea()
                SceneCaptureReader { isScreenCaptured = $0 }
            }
        }
        // The keyboard's height is fixed, so past this size keys and cards would cut their text.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .environment(\.colorScheme, keyboardColorScheme)
        .environment(\.pestoAccent, resolvedAccent)
        .environment(\.pestoAccentLabel, resolvedAccentLabel)
        .environment(\.pestoSurface, resolvedSurface)
        .tint(resolvedAccent)
        .sensoryFeedback(.impact(weight: .light), trigger: feedback?.id)
        .onDisappear {
            feedbackTask?.cancel()
            feedbackTask = nil
            closeSnippetFill()
            loadingStage = .quiet
        }
        .task(id: model.isLoadingClips) {
            guard model.isLoadingClips else {
                loadingStage = .quiet
                return
            }
            loadingStage = .quiet
            try? await Task.sleep(for: .milliseconds(90))
            guard !Task.isCancelled, model.isLoadingClips else { return }
            loadingStage = .paperCards
            try? await Task.sleep(for: .milliseconds(260))
            guard !Task.isCancelled, model.isLoadingClips else { return }
            loadingStage = .delayedSpinner
            model.announce(String(localized: "Loading clips"))
        }
        .onChange(of: model.menuRevision) { _, _ in
            if let pendingSnippet, !model.menu.entries(for: .all).contains(pendingSnippet.entry) { closeSnippetFill() }
        }
        #if DEBUG || PESTO_TEST_HOOKS
        .onChange(of: model.benchSelectedChip, initial: true) { _, next in
                guard let next else { return }
                model.clearShelfFilter()
                chip = next
            }
        #endif
            .onChange(of: hidesForCapture) { _, hidden in if hidden { closeSnippetFill() } }
    }

    private var selectedChip: KeyboardMenu.Chip? {
        let available = model.menu.chips.map(\.chip)
        if let chip, available.contains(chip) { return chip }
        return available.first
    }

    private var shown: [QuickInsertEntry] {
        if let filter = model.shelfFilter { return filter.entries(in: model.menu) }
        guard let selectedChip else { return [] }
        return model.menu.entries(for: selectedChip)
    }

    @ViewBuilder
    private var content: some View {
        switch model.menu.state {
        case _ where model.isLoadingClips && !showsPad:
            loadingShelfContent
        case .restricted:
            VStack(spacing: 8) {
                note("To show your clips, allow Full Access in Settings > General > Keyboard > Keyboards > Pesto.")
                KeyboardPad(insert: keys.insert)
            }
        case _ where showsPad:
            KeyboardPad(insert: keys.insert)
        case .unavailable:
            VStack(spacing: 8) {
                note("Open Pesto once so your clips are ready here.")
                if let openURL = keys.openURL {
                    settingsPill("Open Pesto Settings") { openURL(AppLink.url(for: .keyboardSettings)) }
                }
                KeyboardPad(insert: keys.insert)
            }
        case .locked:
            VStack(spacing: 8) {
                Label("Pesto is Locked", systemImage: "lock.fill")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                if let openURL = keys.openURL {
                    Button {
                        openURL(AppLink.url(for: .unlock))
                    } label: {
                        Label("Unlock in Pesto", systemImage: "lock.open")
                            .font(.caption.weight(.medium))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(.ultraThinMaterial, in: .capsule)
                    }
                    .buttonStyle(.plain)
                }
            }
        case .empty:
            VStack(spacing: 8) {
                if !showsPad {
                    KeyboardCaptureChip(model: model)
                }
                note("No text clips yet. Clips with secrets never appear here.")
                if let openURL = keys.openURL {
                    settingsPill("Keyboard Settings") { openURL(AppLink.url(for: .keyboardSettings)) }
                }
            }
        case .ready:
            if model.shelfFilter != nil, shown.isEmpty {
                note("No clips match.")
            } else {
                shelf
            }
        }
    }

    @ViewBuilder
    private var loadingChipSlot: some View {
        if loadingStage == .quiet {
            Color.clear
                .frame(height: 30)
                .accessibilityHidden(true)
        } else {
            KeyboardLoadingChips(isDark: keyboardColorScheme == .dark)
        }
    }

    @ViewBuilder
    private var loadingShelfContent: some View {
        let isRegular = sizeClass == .regular
        let isLandscape = verticalSizeClass == .compact
        let rowCount = KeyboardLayout.rows(
            size: model.keyboardSize,
            isRegular: isRegular,
            isLandscape: isLandscape
        )
        let cardSize = KeyboardLayout.cardSize(size: model.keyboardSize, isRegular: isRegular)
        ZStack {
            if loadingStage == .quiet {
                Color.clear
                    .accessibilityHidden(true)
            } else {
                KeyboardLoadingShelf(
                    rows: rowCount,
                    card: cardSize,
                    isDark: keyboardColorScheme == .dark,
                    reduceTransparency: reduceTransparency
                )
            }
            if loadingStage == .delayedSpinner {
                ProgressView("Loading clips\u{2026}")
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.ultraThinMaterial, in: .capsule)
            }
        }
    }

    private func settingsPill(_ title: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: "gearshape")
                .font(.caption.weight(.medium))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(.ultraThinMaterial, in: .capsule)
        }
        .buttonStyle(.plain)
    }

    private func note(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal)
    }

    private var chipRow: some View {
        HStack(spacing: 6) {
            KeyboardCaptureChip(model: model)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    if let selection = model.selection {
                        KeyboardChip(
                            title: String(localized: "Save Selection"), symbolName: "plus", isSelected: false,
                            isDimmed: false
                        ) { keys.saveSelection?(selection) }
                            .accessibilityHint(Text("Saves the selected text to Pesto"))
                    }
                    if let filter = model.shelfFilter { termChip(filter) }
                    ForEach(model.menu.chips, id: \.chip) { label in
                        KeyboardChip(
                            title: label.title, symbolName: label.symbolName,
                            isSelected: model.shelfFilter == nil && label.chip == selectedChip, isDimmed: false,
                            tint: label.color.isEmpty ? nil : Color(hex: label.color)
                        ) {
                            model.clearShelfFilter()
                            chip = label.chip
                        }
                    }
                    KeyboardChip(title: nil, symbolName: "gearshape", isSelected: false, isDimmed: false) {
                        showsSettings = true
                    }
                    .accessibilityLabel(Text("Keyboard Settings"))
                }
            }
            .keyboardScrollEdgesHidden()

            Button { setSearching(true) } label: {
                Image(systemName: "magnifyingglass")
                    .font(.subheadline.weight(.semibold))
                    .frame(width: 34, height: 30)
            }
            .buttonStyle(KeyboardKeyStyle())
            .clipShape(.capsule)
            .accessibilityLabel(Text("Search Clips"))
        }
        .environment(\.layoutDirection, KeyboardLetters.isActiveLocaleRTL ? .rightToLeft : .leftToRight)
        .fixedSize(horizontal: false, vertical: true)
    }

    /// The search Done kept: a tap opens the search again with the term, the clear button shows the chip's clips.
    private func termChip(_ filter: KeyboardShelfFilter) -> some View {
        let isAsked = if case .asked = filter { true } else { false }
        return HStack(spacing: 2) {
            KeyboardChip(
                title: filter.title, symbolName: isAsked ? "sparkles" : "magnifyingglass", isSelected: true,
                isDimmed: false
            ) {
                model.reopenSearch()
                keys.relayout()
            }
            .accessibilityLabel(isAsked ? Text("Asked: \(filter.title)") : Text("Search: \(filter.title)"))
            .accessibilityHint(isAsked ? Text("Edits the question") : Text("Edits the search"))
            Button(action: model.clearShelfFilter) {
                Image(systemName: "xmark.circle.fill")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(width: 30, height: 30)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Clear Search"))
        }
    }

    private func finishSearch() {
        model.finishSearch()
        keys.relayout()
    }

    private func setKeyboardSize(_ size: KeyboardSize) {
        if let setKeyboardSize = keys.setKeyboardSize {
            setKeyboardSize(size)
        } else {
            model.keyboardSize = size
            keys.relayout()
        }
    }

    func showFeedback(_ kind: KeyboardClipKey.Feedback, for id: UUID, duration: Duration) {
        feedback = (id, kind)
        let announcement = switch kind {
        case .inserted: String(localized: "Inserted ✓")
        case .copiedImage: String(localized: "Copied, paste it")
        case .copiedSmallImage: String(localized: "Small copy. Open Pesto for the original.")
        }
        UIAccessibility.post(notification: .announcement, argument: announcement)
        feedbackTask?.cancel()
        feedbackTask = Task { @MainActor in
            try? await Task.sleep(for: duration)
            guard !Task.isCancelled else { return }
            if feedback?.id == id, feedback?.kind == kind { feedback = nil }
        }
    }
}

private extension KeyboardRootView {
    var shelf: some View {
        let isRegular = sizeClass == .regular
        let isLandscape = verticalSizeClass == .compact
        let rowCount = KeyboardLayout.rows(
            size: model.keyboardSize,
            isRegular: isRegular,
            isLandscape: isLandscape
        )
        let cardSize = KeyboardLayout.cardSize(size: model.keyboardSize, isRegular: isRegular)
        let rows = Array(repeating: GridItem(.fixed(cardSize.height), spacing: 6), count: rowCount)
        return ScrollView(.horizontal, showsIndicators: false) {
            LazyHGrid(rows: rows, spacing: 6) {
                ForEach(shown) { entry in
                    cardView(entry: entry, cardSize: cardSize)
                }
            }
        }
        .keyboardScrollEdgesHidden()
        .environment(\.layoutDirection, KeyboardLetters.isActiveLocaleRTL ? .rightToLeft : .leftToRight)
        .id(shownIdentity)
    }

    @ViewBuilder
    func cardView(entry: QuickInsertEntry, cardSize: CGSize) -> some View {
        let entryFeedback = feedback?.id == entry.id ? feedback?.kind : nil
        KeyboardClipKey(
            entry: entry,
            cardSize: cardSize,
            feedback: entryFeedback,
            theme: model.menu.accent,
            appIcon: model.menu.appIcon(for: entry),
            mediaRevision: model.mediaReloadRevision,
            thumbnailRevision: entry.kind == .image ? model.thumbnailPredecodeRevision : 0
        )
        .equatable()
        .modifier(KeyboardCardActions(
            entry: entry,
            returnsAfterInsert: model.menu.returnsAfterInsert,
            choose: { longPress in
                if entry.kind == .image {
                    copyPicture(entry)
                } else {
                    insert(entry, longPress: longPress)
                }
            },
            useRecognizedText: { text in insertRecognizedText(text, for: entry) }
        ))
    }

    /// A new chip or search starts the row at its first card.
    var shownIdentity: ShownIdentity {
        ShownIdentity(chip: selectedChip, filterTitle: model.shelfFilter?.title)
    }

    func setSearching(_ isOn: Bool) {
        if isOn {
            model.openSearch()
            let menu = model.menu
            Task.detached(priority: .userInitiated) {
                menu.warmSearchIndex()
            }
        } else {
            model.closeSearch()
        }
        keys.relayout()
    }

    var bottomRow: some View {
        HStack(spacing: 6) {
            if model.menu.state != .restricted {
                Button { showsPad.toggle() } label: {
                    padToggleLabel.frame(width: 50, height: 42)
                }
                .buttonStyle(KeyboardKeyStyle(isFunction: true))
            }
            if model.showsGlobeKey {
                GlobeKey(controller: controller)
                    .frame(width: 44, height: 42)
            }
            Button { keys.insert(" ") } label: {
                Text("Space").frame(maxWidth: .infinity, minHeight: 42)
            }
            .buttonStyle(KeyboardKeyStyle())
            .buttonRepeatBehavior(.enabled)
            Button(action: keys.deleteBackward) {
                Image(systemName: "delete.left").frame(width: 50, height: 42)
            }
            .buttonStyle(KeyboardKeyStyle(isFunction: true))
            .buttonRepeatBehavior(.enabled)
            .accessibilityLabel(Text("Delete"))
            Button { keys.insert("\n") } label: {
                Text("return").frame(width: 88, height: 42)
            }
            .buttonStyle(KeyboardKeyStyle(isFunction: true))
            .accessibilityLabel(Text("Return"))
        }
        .font(.body)
        .tint(.primary)
    }

    @ViewBuilder
    var padToggleLabel: some View {
        if showsPad {
            Image(systemName: "rectangle.on.rectangle")
                .accessibilityLabel(Text("Clips"))
        } else {
            Text(verbatim: "123")
                .accessibilityLabel(Text("Numbers"))
        }
    }
}

extension View {
    @ViewBuilder
    func keyboardScrollEdgesHidden() -> some View {
        if #available(iOS 26, *) {
            scrollEdgeEffectHidden(true, for: .all)
        } else {
            self
        }
    }
}

private struct KeyboardLoadingChips: View {
    let isDark: Bool

    var body: some View {
        HStack(spacing: 6) {
            ForEach([48.0, 68.0, 76.0], id: \.self) { width in
                Capsule()
                    .fill(Color.primary.opacity(isDark ? 0.07 : 0.055))
                    .frame(width: width, height: 28)
            }
            Spacer(minLength: 0)
            Capsule()
                .fill(Color.primary.opacity(isDark ? 0.08 : 0.06))
                .frame(width: 34, height: 30)
        }
        .frame(height: 30)
        .environment(\.layoutDirection, KeyboardLetters.isActiveLocaleRTL ? .rightToLeft : .leftToRight)
        .accessibilityHidden(true)
    }
}

private struct KeyboardLoadingShelf: View {
    let rows: Int
    let card: CGSize
    let isDark: Bool
    let reduceTransparency: Bool
    @Environment(\.colorSchemeContrast) private var contrast

    private static let shape = RoundedRectangle(cornerRadius: CardGridLayout.cornerRadius, style: .continuous)

    var body: some View {
        let fillOpacity: Double = if isDark {
            reduceTransparency ? 0.14 : 0.065
        } else {
            reduceTransparency ? 0.90 : 0.72
        }
        HStack(alignment: .top, spacing: 6) {
            ForEach(0..<8, id: \.self) { _ in
                VStack(spacing: 6) {
                    ForEach(0..<rows, id: \.self) { _ in
                        Self.shape
                            .fill(Color.white.opacity(fillOpacity))
                            .overlay {
                                Self.shape.strokeBorder(
                                    Color.primary.opacity(contrast == .increased ? 0.25 : 0.08),
                                    lineWidth: 0.75
                                )
                            }
                            .frame(width: card.width, height: card.height)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .environment(\.layoutDirection, KeyboardLetters.isActiveLocaleRTL ? .rightToLeft : .leftToRight)
        .clipped()
        .accessibilityHidden(true)
    }
}
