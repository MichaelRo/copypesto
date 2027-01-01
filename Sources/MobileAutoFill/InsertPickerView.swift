// SPDX-License-Identifier: MIT
import PestoExtensionCore
import PestoMobileUI
import SwiftUI

/// The list AutoFill shows when the person asks Pesto for text: Pinned, Snippets and Recent, with a search.
struct InsertPickerView: View {
    let menu: QuickInsertMenu
    let insert: (QuickInsertEntry) -> Void
    var insertText: ((String) -> Void)?
    let cancel: () -> Void
    var unlock: (() -> Void)?
    var clock: () -> Date = { .now }
    @State private var query = ""
    @State private var activeChip: QuickInsertMenu.Chip = .all
    @State private var filter = QuickInsertMenu.Filter()
    @State private var askedQuery: AskPestoQuery?
    @State private var asker = KeyboardAsk()
    @State private var pendingFill: PendingAutoFillSnippet?
    @State private var rowWidth: CGFloat = 360
    @State private var isExpiredLock = false
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var typeSize

    private var theme: WidgetSnapshot.Theme {
        menu.accent ?? .brand
    }

    private var resolvedAccent: Color {
        Color(hex: theme.accent(dark: colorScheme == .dark)) ?? BrandAccent.color
    }

    private var resolvedAccentLabel: Color {
        let hex = theme.accent(dark: colorScheme == .dark)
        return Color(hex: ContrastRatio.labelHex(onFill: hex)) ?? .white
    }

    private var ground: Color {
        Color(hex: theme.ground(dark: colorScheme == .dark))
            ?? Color(uiColor: .systemGroupedBackground)
    }

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Insert from Pesto")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel", action: cancel)
                    }
                }
        }
        .tint(resolvedAccent)
        .environment(\.pestoAccent, resolvedAccent)
        .environment(\.pestoAccentLabel, resolvedAccentLabel)
        .environment(\.pestoSurface, ground)
        .environment(\.pestoCardFill, colorScheme == .dark ? Color(hex: theme.card(dark: true)) : nil)
        .sheet(item: $pendingFill) { fill in
            AutoFillSnippetSheet(fill: fill) { expanded in
                pendingFill = nil
                guard !checkExpiredLock() else { return }
                if let insertText {
                    insertText(expanded)
                } else {
                    insert(fill.entry)
                }
            }
        }
        .task(id: menu.expiresAt) {
            guard let expiresAt = menu.expiresAt else { return }
            let remaining = expiresAt.timeIntervalSince(clock())
            if remaining > 0 {
                try? await Task.sleep(for: .seconds(remaining))
            }
            guard !Task.isCancelled else { return }
            _ = checkExpiredLock()
        }
        .onChange(of: query) { _, _ in
            asker.cancel()
            askedQuery = nil
        }
        .onDisappear {
            asker.cancel()
        }
    }

    private var effectiveState: QuickInsertMenu.State {
        if isExpiredLock || menu.isLockedAt(clock()) { return .locked }
        return menu.state
    }

    @discardableResult
    private func checkExpiredLock() -> Bool {
        guard menu.isLockedAt(clock()) else { return false }
        isExpiredLock = true
        pendingFill = nil
        asker.cancel()
        askedQuery = nil
        filter = QuickInsertMenu.Filter()
        return true
    }

    @ViewBuilder
    private var content: some View {
        switch effectiveState {
        case .unavailable:
            ContentUnavailableView(
                "Nothing to Insert Yet",
                systemImage: "text.insert",
                description: Text("Open Pesto once so your clips are ready here.")
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(ground.ignoresSafeArea())
        case .locked:
            ContentUnavailableView {
                Label("Pesto is Locked", systemImage: "lock.fill")
            } description: {
                Text("Open Pesto and unlock to insert clips.")
            } actions: {
                if let unlock {
                    Button("Unlock in Pesto", systemImage: "lock.open", action: unlock)
                        .buttonStyle(.pestoProminent)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(ground.ignoresSafeArea())
        case .empty:
            ContentUnavailableView(
                "No Text Clips",
                systemImage: "text.insert",
                description: Text("Your pinned and recent text clips appear here. Clips with secrets never do.")
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(ground.ignoresSafeArea())
        case .ready:
            grid
        }
    }

    private var displayedGroups: [QuickInsertMenu.Group] {
        let now = clock()
        if let asked = askedQuery {
            return menu.groups(
                keywords: asked.keywords,
                types: asked.types,
                range: asked.range,
                remoteOnly: asked.remoteOnly,
                sensitiveOnly: asked.sensitiveOnly,
                chip: activeChip,
                now: now
            )
        }
        return menu.groups(matching: query, chip: activeChip, filter: filter, now: now)
    }

    private var offersAsk: Bool {
        menu.asksWithModel
            && askedQuery == nil
            && AskHeuristic.offersAsk(text: query, lastAppliedKeywords: nil)
    }

    private var hasFilterOptions: Bool {
        menu.state == .ready
    }

    private var grid: some View {
        let groups = displayedGroups
        let columnsCount = CardGridLayout.columnCount(
            width: rowWidth, isAccessibilitySize: typeSize.isAccessibilitySize
        )
        let cardWidth = CardGridLayout.cardWidth(rowWidth: rowWidth, columns: columnsCount)
        let columns = Array(
            repeating: GridItem(.flexible(), spacing: CardGridLayout.spacing, alignment: .top),
            count: columnsCount
        )
        let showsChipBar = menu.chips.count > 1 || hasFilterOptions
        let showsAskBanner = offersAsk || askedQuery != nil
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 18) {
                ForEach(groups) { group in
                    VStack(alignment: .leading, spacing: 10) {
                        LazyVGrid(columns: columns, spacing: CardGridLayout.spacing) {
                            ForEach(group.entries) { entry in
                                cardButton(entry, width: cardWidth)
                            }
                        }
                        .padding(.horizontal, CardGridLayout.margin)
                    }
                }
            }
            .padding(.top, 8)
            .padding(.bottom, 20)
        }
        .onGeometryChange(for: CGFloat.self) { max(0, $0.size.width - CardGridLayout.margin * 2) } action: {
            rowWidth = $0
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if showsChipBar || showsAskBanner {
                VStack(alignment: .leading, spacing: 6) {
                    if showsChipBar {
                        chipBar
                    }
                    if showsAskBanner {
                        askBanner
                            .padding(.horizontal, CardGridLayout.margin)
                            .padding(.top, showsChipBar ? 0 : 8)
                            .padding(.bottom, 8)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(ground.opacity(0.95))
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Text("Clips only, never passwords")
                .font(.caption2)
                .pestoQuiet()
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .background(ground.opacity(0.92))
        }
        .background(ground.ignoresSafeArea())
        .overlay {
            if groups.isEmpty {
                if filter.isActive || askedQuery != nil {
                    ContentUnavailableView {
                        Label("No Matching Clips", systemImage: "line.3.horizontal.decrease.circle")
                    } description: {
                        Text("Try clearing a filter or changing your search.")
                    } actions: {
                        Button("Clear Filters") {
                            filter = QuickInsertMenu.Filter()
                            askedQuery = nil
                        }
                        .buttonStyle(.pestoProminent)
                    }
                } else {
                    ContentUnavailableView.search(text: query)
                }
            }
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always))
    }
}

private extension InsertPickerView {
    @ViewBuilder
    var askBanner: some View {
        if let asked = askedQuery {
            HStack(spacing: 8) {
                Label(asked.summary, systemImage: "sparkles")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(resolvedAccent)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Button("Clear") {
                    askedQuery = nil
                }
                .font(.caption.weight(.semibold))
                .frame(minHeight: 36)
                .contentShape(.rect)
                .accessibilityLabel(Text("Clear Ask Pesto filter"))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 2)
            .background(resolvedAccent.opacity(0.12), in: Capsule())
        } else {
            Button {
                asker.ask(query, asksWithModel: menu.asksWithModel) { result in
                    guard !checkExpiredLock() else { return }
                    if result.hasFilters || !result.keywords.isEmpty {
                        filter = QuickInsertMenu.Filter()
                        askedQuery = result
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    if asker.isAsking {
                        ProgressView()
                            .controlSize(.mini)
                            .tint(resolvedAccentLabel)
                    } else {
                        Image(systemName: "sparkles")
                            .font(.caption.weight(.semibold))
                            .accessibilityHidden(true)
                    }
                    Text(asker.isAsking ? "Asking Pesto…" : "Ask Pesto")
                        .font(.caption.weight(.semibold))
                }
                .foregroundStyle(resolvedAccentLabel)
                .padding(.horizontal, 12)
                .frame(minHeight: 36)
                .background(resolvedAccent, in: Capsule())
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(asker.isAsking)
        }
    }

    var chipBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(menu.chips, id: \.chip) { label in
                    let isActive = activeChip == label.chip
                    Button {
                        activeChip = label.chip
                    } label: {
                        HStack(spacing: 5) {
                            CollectionIcon(symbol: label.symbolName)
                                .font(.caption)
                            Text(label.title)
                                .lineLimit(1)
                        }
                    }
                    .buttonStyle(MobileChipStyle(
                        isActive: isActive,
                        tint: label.color.isEmpty ? nil : Color(hex: label.color),
                        chipHeight: 30,
                        touchMinimum: 36
                    ))
                    .accessibilityAddTraits(isActive ? .isSelected : [])
                }
                if hasFilterOptions {
                    filterMenuChip
                }
                if filter.isActive {
                    activeFilterChips
                }
            }
            .padding(.horizontal, CardGridLayout.margin)
            .padding(.vertical, 8)
        }
    }

    var filterMenuChip: some View {
        Menu {
            if menu.availableKinds.count > 1 {
                Menu("Kind") {
                    ForEach(menu.availableKinds, id: \.self) { kind in
                        let selected = filter.kinds.contains(kind)
                        Button {
                            askedQuery = nil
                            if selected { filter.kinds.remove(kind) } else { filter.kinds.insert(kind) }
                        } label: {
                            if selected {
                                Label(kind.presentation.label, systemImage: "checkmark")
                            } else {
                                Text(kind.presentation.label)
                            }
                        }
                    }
                }
            }
            Menu("When") {
                ForEach(
                    [
                        (SearchDateFilter.all, String(localized: "Any Time")),
                        (.today, String(localized: "Today")),
                        (.yesterday, String(localized: "Yesterday")),
                        (.week, String(localized: "This Week")),
                        (.month, String(localized: "This Month"))
                    ],
                    id: \.0
                ) { option, title in
                    Button {
                        askedQuery = nil
                        filter.dateFilter = option
                    } label: {
                        if filter.dateFilter == option {
                            Label(title, systemImage: "checkmark")
                        } else {
                            Text(title)
                        }
                    }
                }
            }
            if !menu.availableSources.isEmpty {
                Menu("From App") {
                    Button {
                        askedQuery = nil
                        filter.sourceBundleID = nil
                    } label: {
                        if filter.sourceBundleID == nil {
                            Label("Any App", systemImage: "checkmark")
                        } else {
                            Text("Any App")
                        }
                    }
                    ForEach(menu.availableSources) { source in
                        Button {
                            askedQuery = nil
                            filter.sourceBundleID = source.bundleID
                        } label: {
                            if filter.sourceBundleID == source.bundleID {
                                Label(source.name, systemImage: "checkmark")
                            } else {
                                Text(source.name)
                            }
                        }
                    }
                }
            }
            if menu.hasRemoteEntries {
                Button {
                    askedQuery = nil
                    filter.otherDevicesOnly.toggle()
                } label: {
                    if filter.otherDevicesOnly {
                        Label("From Other Devices", systemImage: "checkmark")
                    } else {
                        Text("From Other Devices")
                    }
                }
            }
            if filter.isActive {
                Divider()
                Button("Clear Filters", role: .destructive) {
                    askedQuery = nil
                    filter = QuickInsertMenu.Filter()
                }
            }
        } label: {
            HStack(spacing: 4) {
                Image(
                    systemName: filter.isActive
                        ? "line.3.horizontal.decrease.circle.fill"
                        : "line.3.horizontal.decrease.circle"
                )
                .font(.caption)
                Text("Filter")
                    .lineLimit(1)
            }
        }
        .buttonStyle(MobileChipStyle(isActive: filter.isActive, tint: resolvedAccent, chipHeight: 30, touchMinimum: 36))
    }

    @ViewBuilder
    var activeFilterChips: some View {
        ForEach(menu.availableKinds.filter { filter.kinds.contains($0) }, id: \.self) { kind in
            removableFilterChip(kind.presentation.label) { filter.kinds.remove(kind) }
        }
        if filter.dateFilter != .all {
            removableFilterChip(dateFilterLabel(filter.dateFilter)) { filter.dateFilter = .all }
        }
        if let bundleID = filter.sourceBundleID,
           let source = menu.availableSources.first(where: { $0.bundleID == bundleID })
        {
            removableFilterChip(source.name) { filter.sourceBundleID = nil }
        }
        if filter.otherDevicesOnly {
            removableFilterChip(String(localized: "Other Devices")) { filter.otherDevicesOnly = false }
        }
    }

    func removableFilterChip(_ title: String, remove: @escaping () -> Void) -> some View {
        Button(action: remove) {
            HStack(spacing: 4) {
                Text(title).lineLimit(1)
                Image(systemName: "xmark")
                    .font(.caption2.weight(.semibold))
                    .accessibilityHidden(true)
            }
        }
        .buttonStyle(MobileChipStyle(isActive: true, tint: resolvedAccent, chipHeight: 30, touchMinimum: 36))
        .accessibilityLabel(Text("Remove \(title) filter"))
    }

    func dateFilterLabel(_ dateFilter: SearchDateFilter) -> String {
        switch dateFilter {
        case .today: String(localized: "Today")
        case .yesterday: String(localized: "Yesterday")
        case .week: String(localized: "This Week")
        case .month: String(localized: "This Month")
        case .all, .last, .custom: String(localized: "Date")
        }
    }

    func cardButton(_ entry: QuickInsertEntry, width: CGFloat) -> some View {
        let isFillIn = needsFillIn(entry)
        return Button { choose(entry) } label: {
            QuickInsertCardFace(
                entry: entry,
                size: CGSize(width: width, height: (width / CardGridLayout.aspectRatio).rounded()),
                theme: theme,
                appIcon: menu.appIcon(for: entry),
                inCollection: activeChip != .all && entry.section == .collection,
                hasShadow: true
            )
        }
        .buttonStyle(.plain)
        // A button is as large as what is in it, and the card's layouts keep what does not fit far outside the card:
        // VoiceOver and Voice Control would look for it there.
        .contentShape(.accessibility, QuickInsertCardFace.shape)
        .accessibilityLabel(CardPreviewText.spokenExcerpt(entry.label()))
        .accessibilityValue(Self.detail(of: entry).map { CardPreviewText.spokenExcerpt($0) } ?? "")
        .accessibilityHint(isFillIn ? "Opens snippet fill-in" : "Inserts this clip")
    }

    func needsFillIn(_ entry: QuickInsertEntry) -> Bool {
        insertText != nil
            && entry.expandsOnInsert
            && !TemplateExpander.fillsWithoutAsking(entry.text)
    }

    static func detail(of entry: QuickInsertEntry) -> String? {
        let line = entry.text.split(whereSeparator: \.isNewline).lazy
            .map { $0.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty && $0 != entry.title }
        return line.map { String($0.prefix(QuickInsertPolicy.maxTitleCharacters)) }
    }

    func choose(_ entry: QuickInsertEntry) {
        guard !checkExpiredLock() else { return }
        if insertText != nil,
           let plan = SnippetCopyPlan.plan(for: entry.text, isSnippet: entry.expandsOnInsert),
           plan.needsSheet
        {
            pendingFill = PendingAutoFillSnippet(entry: entry, plan: plan)
            return
        }
        insert(entry)
    }
}
