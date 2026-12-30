// SPDX-License-Identifier: MIT
import PestoExtensionCore
import PestoMobileUI
import SwiftUI
import UIKit

/// The search page (ADR 0022): Pesto's own search field, the matching clips in one row, and letters (or numbers) that
/// type into that field only. Picking a clip is the one thing that reaches the app, through `pick`.
struct KeyboardSearchPage: View {
    let model: KeyboardModel
    /// iOS's switch key, built by the root: the page holds no input controller, so nothing on it can reach the field.
    let globe: GlobeKey?
    let pick: (QuickInsertEntry, _ longPress: Bool) -> Void
    var pickRecognizedText: (QuickInsertEntry, String) -> Void = { _, _ in }
    let close: () -> Void

    @State private var showsDigits = false
    @State private var layoutIndex = 0
    @State private var isSpacePressed = false
    @Environment(\.pestoAccent) private var accent
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    private var isRegular: Bool {
        sizeClass == .regular
    }

    private var isLandscape: Bool {
        verticalSizeClass == .compact
    }

    private var layouts: [SearchKeyboardLayout] {
        KeyboardLetters.resolvedLayouts()
    }

    private var activeLayout: SearchKeyboardLayout {
        layouts[layoutIndex % layouts.count]
    }

    private var searchDirection: LayoutDirection {
        activeLayout.isRTL ? .rightToLeft : .leftToRight
    }

    private var query: KeyboardQuery {
        model.searchQuery ?? KeyboardQuery()
    }

    private var results: [QuickInsertEntry] {
        if let search = query.search { return model.menu.entries(matching: search) }
        return model.menu.chips.first.map { model.menu.entries(for: $0.chip) } ?? []
    }

    private var inputMethodLanguageName: String? {
        guard let missing = KeyboardLetters.inputMethodLanguages().first else { return nil }
        return Locale.current.localizedString(forLanguageCode: missing)
    }

    private var placeholder: Text {
        Text("Search your clips")
    }

    static func showsSearchGlyph(for queryText: String) -> Bool {
        !queryText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var showsSearchIcon: Bool {
        Self.showsSearchGlyph(for: query.text)
    }

    private var showsInputMethodHint: Bool {
        inputMethodLanguageName != nil && query.text.isEmpty
    }

    private var fit: KeyboardSearchLayout {
        KeyboardSearchLayout.fitting(
            size: model.keyboardSize, isRegular: isRegular, isLandscape: isLandscape,
            extraTopHeight: showsInputMethodHint ? 34 : 0
        )
    }

    var body: some View {
        let fit = fit
        let showsInputMethodHint = showsInputMethodHint
        VStack(spacing: 0) {
            topRow(fit).padding(.bottom, showsInputMethodHint ? 2 : fit.sectionGap)
            if showsInputMethodHint, let name = inputMethodLanguageName {
                Text("Switch to the system keyboard to type \(name)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 4)
                    .padding(.bottom, fit.sectionGap)
            }
            if fit.matches != .inline {
                matchRow(fit).frame(height: fit.trayHeight).padding(.bottom, fit.sectionGap)
            }
            // What the keys leave above their system height sits here, so the keys stay at the bottom as iOS's do.
            Spacer(minLength: 0)
            VStack(spacing: fit.rowGap) {
                KeyboardLetters(
                    model: model, layout: showsDigits ? .digits : .letters(activeLayout),
                    done: isRegular ? close : nil, showsSearchIcon: showsSearchIcon, fit: fit
                )
                .zIndex(1)
                bottomRow(height: fit.keyHeight)
            }
        }
        .frame(maxHeight: .infinity)
    }

    /// The field, with the matches beside it when they share its row.
    @ViewBuilder
    private func topRow(_ fit: KeyboardSearchLayout) -> some View {
        if fit.matches == .inline {
            // The field keeps most of the row and never less than room for a few letters; the matches take the rest.
            GeometryReader { row in
                let fieldWidth = max(row.size.width * 0.42, 128).rounded()
                HStack(spacing: 8) {
                    field(height: fit.fieldHeight)
                        .frame(width: fieldWidth)
                        .environment(\.layoutDirection, searchDirection)
                    matchRow(fit)
                }
                .environment(\.layoutDirection, searchDirection)
            }
            .frame(height: fit.fieldHeight)
        } else {
            field(height: fit.fieldHeight)
                .environment(\.layoutDirection, searchDirection)
        }
    }

    /// Drawn like the system keyboard's own search fields: a capsule with a letter key's fill and shadow, a magnifying
    /// glass and a placeholder, and the caret right after the last letter.
    private func field(height: CGFloat) -> some View {
        let dark = colorScheme == .dark
        return HStack(spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                // The caret sits on the text with no gap: the stack's spacing read as a space after the last letter.
                HStack(spacing: 0) {
                    if query.text.isEmpty {
                        caret
                        placeholder.foregroundStyle(.secondary)
                            .lineLimit(1)
                            .padding(.leading, 1)
                    } else {
                        Text(verbatim: query.text)
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .truncationMode(.head)
                        caret
                    }
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isSearchField)
            if !query.text.isEmpty {
                Button(action: model.clearSearch) {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Clear Search"))
            }
        }
        .font(isRegular ? .title3 : .body)
        .padding(.horizontal, 12)
        .frame(height: height)
        .frame(maxWidth: .infinity)
        .background {
            Capsule()
                .fill(KeyboardKeyStyle.fill(
                    isAccent: false, isFunction: false, pressed: false, dark: dark, accent: accent
                ))
                .shadow(color: KeyboardChrome.keyShadow(dark: dark), radius: 0, x: 0, y: 1)
        }
    }

    private var caret: some View {
        KeyboardSearchCaret(color: accent, lastEdit: query.text)
    }

    /// The matches, led by the Ask control once the field holds words (ADR 0022). While actively typing a trailing
    /// `@` or `from:` token, compact zero-height autocomplete pills sit in the existing match row with zero added
    /// vertical chrome (D5).
    @ViewBuilder
    private func matchRow(_ fit: KeyboardSearchLayout) -> some View {
        let hints = KeyboardTokenAutocomplete.suggestions(for: query.text, in: model.menu)
        if !hints.isEmpty {
            autocompleteRow(fit, hints: hints)
        } else {
            let offersAsk = AskHeuristic.offersAsk(text: query.text, lastAppliedKeywords: nil)
            let currentResults = results
            if !offersAsk, currentResults.isEmpty {
                noMatches
            } else {
                HStack(spacing: 6) {
                    if offersAsk {
                        KeyboardAskControl(
                            form: askForm(fit), isQuestion: AskHeuristic.looksLikeQuestion(query.text),
                            isAsking: model.isAsking, ask: { model.ask() }
                        )
                        .padding(.leading, 3)
                    }
                    if currentResults.isEmpty {
                        // Beside the field there is no room for both; Ask says more than a cut-off "No clips match."
                        if offersAsk, fit.matches == .inline { Spacer(minLength: 0) } else { noMatches }
                    } else {
                        matches(fit, results: currentResults)
                    }
                }
                .environment(\.layoutDirection, searchDirection)
            }
        }
    }

    private func autocompleteRow(_ fit: KeyboardSearchLayout, hints: [SearchTokenHint]) -> some View {
        let pillHeight = fit.matches == .inline ? fit.fieldHeight - 4 : min(34, fit.trayHeight - 6)
        let dark = colorScheme == .dark
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(hints) { hint in
                    Button {
                        UIDevice.current.playInputClick()
                        model.applySearchAutocomplete(hint)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: hint.symbolName)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(accent)
                                .accessibilityHidden(true)
                            Text(hint.token)
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 10)
                        .frame(height: pillHeight)
                        .background {
                            Capsule()
                                .fill(KeyboardKeyStyle.fill(
                                    isAccent: false, isFunction: false, pressed: false, dark: dark, accent: accent
                                ))
                                .shadow(color: KeyboardChrome.keyShadow(dark: dark), radius: 0, x: 0, y: 1)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(hint.label))
                    .accessibilityHint(Text("Inserts \(hint.token) filter"))
                }
            }
            .padding(.horizontal, 3)
        }
        .keyboardScrollEdgesHidden()
        .environment(\.layoutDirection, searchDirection)
    }

    private var noMatches: some View {
        Text("No clips match.")
            .font(.footnote)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func askForm(_ fit: KeyboardSearchLayout) -> KeyboardAskControl.Form {
        switch fit.matches {
        case .cards: .card(height: KeyboardSearchMetrics.resultCard(size: model.keyboardSize, isRegular: isRegular)
                .height)
        case .strip: .pill(height: fit.trayHeight - 4)
        case .inline: .pill(height: fit.fieldHeight - 4)
        }
    }

    private func matches(_ fit: KeyboardSearchLayout, results: [QuickInsertEntry]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 6) {
                ForEach(results) { entry in
                    match(entry, fit: fit)
                        .modifier(KeyboardCardActions(
                            entry: entry,
                            returnsAfterInsert: model.menu.returnsAfterInsert,
                            choose: { longPress in pick(entry, longPress) },
                            useRecognizedText: { text in pickRecognizedText(entry, text) }
                        ))
                }
            }
            .padding(.horizontal, 3)
            .padding(.vertical, 2)
        }
        .keyboardScrollEdgesHidden()
        .id(Self.rowIdentity(search: query.search, isRTL: activeLayout.isRTL))
    }

    /// The matches start at their first card for each search, and again when the letters change direction: the row
    /// turns around and would keep its place, which is then the oldest end.
    static func rowIdentity(search: String?, isRTL: Bool) -> String {
        "\(isRTL ? "rtl" : "ltr")-\(search ?? "")"
    }

    @ViewBuilder
    private func match(_ entry: QuickInsertEntry, fit: KeyboardSearchLayout) -> some View {
        switch fit.matches {
        case .cards:
            KeyboardClipKey(
                entry: entry,
                cardSize: KeyboardSearchMetrics.resultCard(size: model.keyboardSize, isRegular: isRegular),
                feedback: nil, theme: model.menu.accent, appIcon: model.menu.appIcon(for: entry),
                mediaRevision: model.mediaReloadRevision
            )
            .equatable()
        case .strip:
            KeyboardMatchPill(entry: entry, height: fit.trayHeight - 4)
        case .inline:
            KeyboardMatchPill(entry: entry, height: fit.fieldHeight - 4)
        }
    }

    /// The shelf's bottom row in the same places and widths, with Done where the shelf has Return.
    private func bottomRow(height: CGFloat) -> some View {
        HStack(spacing: 6) {
            Button {
                UIDevice.current.playInputClick()
                showsDigits.toggle()
            } label: {
                Text(verbatim: showsDigits ? "ABC" : "123").frame(width: isRegular ? 86 : 50, height: height)
            }
            .buttonStyle(KeyboardKeyStyle(isFunction: true))
            .accessibilityLabel(showsDigits ? Text("Letters") : Text("Numbers"))
            if let globe {
                globe.frame(width: 44, height: height)
            }
            if layouts.count > 1 { languageKey(height: height) }
            spaceKey(height: height)
            if !isRegular {
                Button {
                    UIDevice.current.playInputClick()
                    close()
                } label: {
                    Group {
                        if showsSearchIcon {
                            Image(systemName: "magnifyingglass").fontWeight(.semibold)
                        } else {
                            Text("Done").fontWeight(.semibold)
                        }
                    }
                    .frame(width: 88, height: height)
                }
                .buttonStyle(KeyboardKeyStyle(isAccent: true))
                .accessibilityLabel(showsSearchIcon ? Text("Search clips") : Text("Done"))
            }
        }
        .font(.body)
    }

    /// The next of the person's own layouts, named in two capitals. Not a globe: iOS's globe leaves Pesto for the next
    /// keyboard, and a second one that only changes these letters would mean two things.
    private func languageKey(height: CGFloat) -> some View {
        let name = Locale.current.localizedString(forLanguageCode: activeLayout.languageCode)?.localizedCapitalized
        return Button(action: nextLayout) {
            Text(verbatim: activeLayout.shortName)
                .font(.callout.weight(.medium))
                .frame(width: isRegular ? 60 : 44, height: height)
        }
        .buttonStyle(KeyboardKeyStyle(isFunction: true))
        .accessibilityLabel(Text("Search Keyboard"))
        .accessibilityAddTraits(.isKeyboardKey)
        .accessibilityValue(Text(verbatim: name ?? activeLayout.shortName))
        .accessibilityHint(Text("Switches to the letters of your next keyboard"))
    }

    /// Space types a space; held, it moves to the next of the person's own layouts, as the language key does.
    private func spaceKey(height: CGFloat) -> some View {
        let isDark = colorScheme == .dark
        return Text("Space")
            .lineLimit(1)
            .frame(maxWidth: .infinity, minHeight: height)
            .background {
                RoundedRectangle(cornerRadius: isRegular ? 7 : 5, style: .continuous)
                    .fill(KeyboardKeyStyle.fill(
                        isAccent: false, isFunction: false, pressed: isSpacePressed, dark: isDark, accent: accent
                    ))
                    .shadow(color: KeyboardChrome.keyShadow(dark: isDark), radius: 0, x: 0, y: 1)
            }
            .contentShape(.rect)
            // A tap and a hold are told apart here; a Button would also type a space at the end of the hold.
            .onTapGesture {
                UIDevice.current.playInputClick()
                model.typeInSearch(" ")
            }
            .onLongPressGesture(
                minimumDuration: 0.5,
                perform: {
                    nextLayout()
                },
                onPressingChanged: { isSpacePressed = $0 }
            )
            .accessibilityElement()
            .accessibilityLabel(Text("Space"))
            .accessibilityAddTraits([.isKeyboardKey, .isButton])
            .accessibilityAction { model.typeInSearch(" ") }
            .accessibilityAction(named: Text("Next Search Keyboard")) { nextLayout() }
    }

    private func nextLayout() {
        guard layouts.count > 1 else { return }
        UIDevice.current.playInputClick()
        showsDigits = false
        layoutIndex = (layoutIndex + 1) % layouts.count
    }
}
