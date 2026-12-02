// SPDX-License-Identifier: MIT

/// What a picture shown whole stands on (ADR 0080, ADR 0088). A blurred, darkened copy of itself frames a photo or a
/// screenshot; a transparent picture (a logo, an icon, a window with its shadow) would only show that copy through its
/// clear parts, so it stands on the card's own ground.
public enum PictureBackdrop: Equatable, Sendable {
    case blurredCopy
    case cardGround

    public static func decide(hasTransparency: Bool) -> PictureBackdrop {
        hasTransparency ? .cardGround : .blurredCopy
    }
}
