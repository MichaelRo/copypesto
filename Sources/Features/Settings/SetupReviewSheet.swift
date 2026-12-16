// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// Review Your Setup on the Mac (ADR 0125): what is worth a look first, then every choice setup made, each with its
/// real control. The rows are computed once when the sheet opens, so nothing moves while the person looks.
struct SetupReviewSheet: View {
    let review: SetupReview
    let openInSettings: (SettingsSection, String) -> Void
    let close: (Set<SetupChoice>) -> Void

    @Environment(\.pestoAccent) private var accent
    @State private var showsEverythingElse: Bool
    @State private var resolved: Set<SetupChoice> = []
    @State private var contentHeight: CGFloat = 0
    @AppStorage(Setting.keepsRemoteCopies) private var keepsRemoteCopies: Bool
    @AppStorage(Setting.linkPreviews) private var linkPreviews: Bool
    @AppStorage(Setting.autoBackupEnabled) private var backupEnabled: Bool

    init(
        review: SetupReview,
        openInSettings: @escaping (SettingsSection, String) -> Void,
        close: @escaping (Set<SetupChoice>) -> Void
    ) {
        self.review = review
        self.openInSettings = openInSettings
        self.close = close
        _showsEverythingElse = State(initialValue: review.worthALook.isEmpty)
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    header
                    if review.worthALook.isEmpty { allSet } else { worthALook }
                    everythingElse
                }
                .padding(24)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            }
            // The sheet hugs what it shows, up to a cap: one row in Worth a look once left a 450 pt gap above Done.
            .frame(height: contentHeight > 0 ? min(contentHeight, Self.maxContentHeight) : nil)
            Divider()
            HStack {
                Spacer()
                Button("Done") { close(resolved) }
                    .buttonStyle(.pestoProminent)
                    .keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier(AccessibilityID.setupReviewDone)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 14)
        }
        .frame(width: 500)
        .onExitCommand { close(resolved) }
        .onChange(of: keepsRemoteCopies) { _, on in mark(.remoteCopies, on) }
        .onChange(of: linkPreviews) { _, on in mark(.linkPreviews, on) }
        .onChange(of: backupEnabled) { _, on in mark(.backup, on) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Review Your Setup")
        .accessibilityIdentifier(AccessibilityID.setupReviewSheet)
    }

    private static let maxContentHeight: CGFloat = 540

    private func mark(_ choice: SetupChoice, _ on: Bool) {
        withAnimation(Motion.animation(.pestoPop)) {
            if on { resolved.insert(choice) } else { resolved.remove(choice) }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Review Your Setup")
                .font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
            Text("Choices that change how Pesto fits this Mac. Each one is yours to make.")
                .font(.callout)
                .pestoQuiet()
                .frame(maxWidth: 400, alignment: .leading)
        }
    }

    private var worthALook: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Worth a look")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
                .accessibilityHint(String(localized: "\(review.worthALook.count) choices"))
            ForEach(review.worthALook, id: \.choice) { row in
                HStack(alignment: .top, spacing: 12) {
                    tile(for: row.choice)
                    SetupChoiceRow(
                        choice: row.choice, note: row.note, style: .worthALook,
                        resolved: resolved.contains(row.choice), openInSettings: openInSettings
                    )
                }
                .padding(.vertical, 12)
                .padding(.horizontal, 14)
                .modifier(SetupCard())
                .accessibilityElement(children: .contain)
            }
        }
        .accessibilityIdentifier(AccessibilityID.setupReviewWorthALook)
    }

    private func tile(for choice: SetupChoice) -> some View {
        Image(systemName: resolved.contains(choice) ? "checkmark" : Self.symbol(for: choice))
            .font(.callout.weight(.semibold))
            .foregroundStyle(accent)
            .frame(width: 28, height: 28)
            .background(RoundedRectangle(cornerRadius: 7).fill(accent.opacity(0.15)))
            .accessibilityHidden(true)
    }

    private static func symbol(for choice: SetupChoice) -> String {
        switch choice {
        case .openShelf: "keyboard"
        case .accessibility: "hand.point.up.left"
        case .pasteAccess: "doc.on.clipboard"
        case .linkPreviews: "link"
        case .remoteCopies: "laptopcomputer.and.iphone"
        case .backup: "externaldrive"
        default: "slider.horizontal.3"
        }
    }

    private var allSet: some View {
        HStack(spacing: 12) {
            Image(systemName: "checkmark")
                .font(.callout.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 32, height: 32)
                .background(Circle().fill(accent))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("You\u{2019}re all set.").font(.body.weight(.semibold))
                Text("Nothing needs a look right now. Every choice is below.").pestoCaption()
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .modifier(SetupCard())
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(AccessibilityID.setupReviewAllSet)
    }

    private var everythingElse: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !review.worthALook.isEmpty {
                Button {
                    withAnimation(Motion.animation(.pestoMove)) { showsEverythingElse.toggle() }
                } label: {
                    HStack(spacing: 4) {
                        Text("Everything else")
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.semibold))
                            .rotationEffect(.degrees(showsEverythingElse ? 90 : 0))
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.pestoLink)
                .accessibilityValue(showsEverythingElse ? "Expanded" : "Collapsed")
                .accessibilityIdentifier(AccessibilityID.setupReviewEverythingElse)
            }
            if showsEverythingElse {
                ForEach(review.sections, id: \.section) { group in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(SetupChoiceText.sectionTitle(group.section))
                            .font(.caption)
                            .pestoQuiet()
                            .accessibilityAddTraits(.isHeader)
                        VStack(spacing: 0) {
                            ForEach(Array(group.rows.enumerated()), id: \.element.choice) { index, row in
                                if index > 0 { Divider() }
                                SetupChoiceRow(choice: row.choice, note: row.note, openInSettings: openInSettings)
                                    .frame(minHeight: 44)
                                    .padding(.vertical, 10)
                                    .padding(.horizontal, 14)
                            }
                        }
                        .modifier(SetupCard())
                    }
                }
            }
        }
    }
}

private struct SetupCard: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(RoundedRectangle(cornerRadius: 12).fill(Color.primary.opacity(0.05)))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.primary.opacity(0.1)))
    }
}
