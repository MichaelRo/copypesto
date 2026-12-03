// SPDX-License-Identifier: MIT
import PestoCore

/// What Show puts on a hidden card once the person has been authenticated: the start of a text, or the picture, which
/// the card then loads through `ThumbnailService` (ADR 0091).
@MainActor
enum CardReveal {
    static func reveal(
        _ item: ClipboardItem,
        authenticate: (@MainActor (String) async -> Bool)?,
        authenticator: any UserAuthenticating = UserAuthenticator.current
    ) async
    -> HiddenClipReveal.RevealedClip? {
        let reason = "Show a clip that is hidden on the shelf"
        let permitted = if let authenticate {
            await authenticate(reason)
        } else {
            await HiddenClipReveal.permitted(isHidden: true, using: authenticator, reason: reason)
        }
        guard permitted else { return nil }
        return HiddenClipReveal.revealed(type: item.type, payload: item.blob?.decryptedData())
    }
}
