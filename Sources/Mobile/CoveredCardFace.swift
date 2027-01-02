// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// A covered card: a secret shows only its mask, a lock and its category, with an eye that asks to Show; anything else
/// covered shows only its kind. Nothing of the content is drawn (ADR 0003).
struct CoveredCardFace: View {
    let item: ClipboardItem
    let isSecret: Bool
    /// The person's own title, the kicker above the lock, the mask or the eye: a name is not the secret (ADR 0015).
    /// Nil under the screen-share cover and Hide Clip Contents, which set `hidesTitle` so the foot line names none.
    var title: String?
    var hidesTitle = false
    var collectionBadge: CardCollectionBadge?
    @Environment(MobileAppState.self) private var appState
    @Environment(\.cardPickReserve) private var pickReserve

    var body: some View {
        if waitsAsAPicture {
            PictureCardFace(image: nil, fit: .fill, title: title) {
                ItemFootLineView(
                    item: item, onPicture: true, showsTitleOnFace: title != nil, hidesTitle: hidesTitle,
                    collectionBadge: nil, covered: true
                )
            }
        } else {
            VStack(alignment: .leading, spacing: CardMetrics.footGap) {
                VStack(alignment: .leading, spacing: CardMetrics.titleGap) {
                    if let title {
                        Text(title)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.primary.opacity(0.95))
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .padding(.trailing, pickReserve)
                    }
                    if isSecret { secretBody } else { coveredBody }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                ItemFootLineView(
                    item: item, showsTitleOnFace: title != nil, hidesTitle: hidesTitle,
                    trailingMark: isSecret && item.type == .image ? item.sensitivity?.badgeLabel : nil,
                    collectionBadge: collectionBadge, covered: !isSecret
                )
            }
            .padding(CardMetrics.inset)
        }
    }

    /// A picture waiting only for its verdict is drawn as a picture that has not loaded yet, edge to edge with its
    /// facts on pills, so it becomes the picture with no step between (ADR 0006). Nothing of the picture is drawn.
    private var waitsAsAPicture: Bool {
        !isSecret && item.type == .image && item.analysisPending && !item.isNSFW
            && !appState.secretReveal.isCoveredForPrivacy(item.id)
    }

    private var secretBody: some View {
        let display = SecretMaskFormatter.parse(category: item.sensitivity, maskedPreview: item.gridPreview)
        return VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .center, spacing: 5) {
                Image(systemName: display.symbolName)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.statusWarning)
                Text(display.eyebrowLabel)
                    .font(.caption2.weight(.semibold))
                    .pestoQuiet()
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: pickReserve > 0 ? pickReserve : appState.secretReveal.canAuthenticate ? 28 : 4)
            }
            if item.type == .image {
                Label("Picture", systemImage: "photo")
                    .font(.caption2.weight(.medium))
                    .pestoQuiet()
            }
            SecretMaskText(display: display)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .overlay(alignment: .topTrailing) {
            if appState.secretReveal.canAuthenticate, pickReserve == 0 {
                Button("Show", systemImage: "eye") { show() }
                    .labelStyle(.iconOnly)
                    .font(.callout)
                    .pestoQuiet()
                    .frame(width: 44, height: 44, alignment: .center)
                    .contentShape(.rect)
                    .offset(x: 12, y: -12)
            }
        }
    }

    private var coveredBody: some View {
        Group {
            if appState.secretReveal.isCoveredForPrivacy(item.id) {
                VStack(spacing: 6) {
                    Image(systemName: "eye.slash.fill").font(.title2)
                    Text(CoverFacts(item: item, number: nil, inCollection: false, now: .now).kind)
                        .font(.caption.weight(.medium))
                    Button("Show") { appState.secretReveal.showUnderCover(item.id) }
                        .font(.caption.weight(.semibold))
                        .buttonStyle(CoverShowStyle())
                        .accessibilityIdentifier(MobileAccessibilityID.showUnderCoverButton)
                }
                .pestoQuiet()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if item.isNSFW {
                VStack(spacing: 6) {
                    Image(systemName: "eye.slash.fill").font(.title2)
                    Text(item.type.presentation.label).font(.caption.weight(.medium))
                    Text("Sensitive content").font(.caption)
                    Button("Show") { appState.secretReveal.showNSFW(item.id) }
                        .font(.caption.weight(.semibold))
                        .buttonStyle(CoverShowStyle())
                        .accessibilityIdentifier(MobileAccessibilityID.showSensitiveButton)
                }
                .pestoQuiet()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if item.analysisPending {
                PendingTextBody()
            }
        }
    }

    private func show() {
        Task { await appState.secretReveal.show(item, reason: String(localized: "Show the hidden clip")) }
    }
}

/// A large text still being judged: the Mac's opaque "Checking" surface, a small spinner over one quiet word.
private struct PendingTextBody: View {
    var body: some View {
        VStack(spacing: 6) {
            ProgressView().controlSize(.small)
            Text("Checking").font(.caption2.weight(.semibold)).pestoQuiet()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityHidden(true)
    }
}

/// The small bordered Show of a covered card, with a 44 point hit area around it.
private struct CoverShowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Capsule().fill(Color.primary.opacity(configuration.isPressed ? 0.18 : 0.10)))
            .foregroundStyle(.primary)
            .frame(minWidth: TouchTarget.minimum, minHeight: TouchTarget.minimum)
            .contentShape(.rect)
    }
}

struct SecretShownBody: View {
    let item: ClipboardItem
    let text: String?
    let metrics: CardMetrics
    var hasTitle = false
    @Environment(MobileAppState.self) private var appState
    @Environment(\.cardPickReserve) private var pickReserve

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            Text(text ?? item.gridPreview)
                .font(.footnote.monospaced())
                .lineLimit(metrics.lines(.footnote, hasTitle: hasTitle))
                .textSelection(.disabled)
            Spacer(minLength: 4)
            if pickReserve == 0 {
                Button("Hide", systemImage: "eye.slash") { appState.secretReveal.hide(item.id) }
                    .labelStyle(.iconOnly)
                    .pestoQuiet()
                    .frame(minWidth: 44, minHeight: 44, alignment: .topTrailing)
                    .contentShape(.rect)
                    .padding(.top, -12)
                    .padding(.trailing, -6)
            }
        }
    }
}
