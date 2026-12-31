// SPDX-License-Identifier: MIT
import Foundation
import PestoCore

/// The clip's properties in the detail's chip row, as the Mac's Clip window shows them: its color always, its expiry
/// and its privacy only once set. Each chip offers the one change the card menu would, and none where the card menu
/// offers none (a secret the scan is sure of, a blurred clip not yet shown, an expiry iOS does not set).
struct ClipPropertyChips: Equatable {
    enum Expiry: Equatable {
        case burnAfterPaste
        case at(Date)
    }

    enum PrivacyKind: Equatable {
        case sensitive, secret
    }

    /// The one way back the chip's menu offers, nil where the card menu offers none either.
    enum PrivacyReversal: Equatable {
        case markNotSensitive, notASecret
    }

    struct Privacy: Equatable {
        let kind: PrivacyKind
        let reversal: PrivacyReversal?
    }

    let mark: ClipMark?
    let expiry: Expiry?
    let changesExpiry: Bool
    let privacy: Privacy?

    // swiftlint:disable:next function_parameter_count
    static func make(
        mark: ClipMark?, expiresAt: Date?, type: ClipboardType, sensitivityRaw: String?, analysisPending: Bool,
        isCoveredByFilter: Bool, isConcealed: Bool, isCoveredForPrivacy: Bool, canSetTimedExpiry: Bool,
        canAuthenticate: Bool
    )
    -> ClipPropertyChips {
        let expiry = expiresAt.map { $0 == .distantPast ? Expiry.burnAfterPaste : .at($0) }
        let privacy: Privacy? = if sensitivityRaw != nil {
            Privacy(
                kind: .secret,
                reversal: SecretChoice.offered(
                    type: type, sensitivityRaw: sensitivityRaw, analysisPending: analysisPending
                ) == .notASecret && canAuthenticate && !isCoveredForPrivacy ? .notASecret : nil
            )
        } else if isCoveredByFilter {
            Privacy(
                kind: .sensitive,
                reversal: CardMenuModel.canMarkSensitive(
                    platform: .iOS, type: type, isHiddenSecret: false, isCovered: isCoveredForPrivacy,
                    isConcealed: isConcealed, isPending: analysisPending
                ) ? .markNotSensitive : nil
            )
        } else {
            nil
        }
        return ClipPropertyChips(
            mark: mark, expiry: expiry, changesExpiry: expiry != nil && canSetTimedExpiry, privacy: privacy
        )
    }

    @MainActor
    init(item: ClipboardItem, state: MobileAppState, isConcealed: Bool, nsfwMode: NSFWMode = .current()) {
        self = Self.make(
            mark: item.mark, expiresAt: item.expiresAt, type: item.type, sensitivityRaw: item.sensitivityRaw,
            analysisPending: item.analysisPending, isCoveredByFilter: item.isCoveredByContentFilter(in: nsfwMode),
            isConcealed: isConcealed, isCoveredForPrivacy: state.secretReveal.isCoveredForPrivacy(item.id),
            canSetTimedExpiry: state.canSetTimedExpiry(of: item), canAuthenticate: state.secretReveal.canAuthenticate
        )
    }

    private init(mark: ClipMark?, expiry: Expiry?, changesExpiry: Bool, privacy: Privacy?) {
        self.mark = mark
        self.expiry = expiry
        self.changesExpiry = changesExpiry
        self.privacy = privacy
    }

    /// The detail's card draws the clip's mark as its grid card does (ADR 0015): a picture or a color takes the tab
    /// alone, and so does a covered card, which never takes the color's wash.
    static func cardMarkStyle(type: ClipboardType, isShown: Bool, accessibility: MarkStyle.Accessibility) -> MarkStyle {
        MarkStyle.decide(
            choice: .both, kind: isShown ? MarkStyle.kind(type: type, showsPicture: false) : .media,
            isSelected: false, isCovered: !isShown, accessibility: accessibility
        )
    }
}
