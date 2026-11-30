// SPDX-License-Identifier: MIT
import Foundation

/// The explanation under the content-filtering picker, which reflects what this Mac can screen.
public enum ContentFilterNotice {
    public static func text(pictureScreeningAvailable: Bool) -> String {
        let modes = "Blur covers flagged clips until you choose Show. Hide keeps them off the shelf unless you "
            + "include them in search. Show turns screening off. Strict skips flagged links using a local address "
            + "check and keeps flagged clips hidden. Link Previews contacts the linked site for its title and picture."
        let manual = "Choose Mark as Sensitive from a clip’s menu to flag it yourself."
        if pictureScreeningAvailable {
            return "Picture screening uses your Mac’s on-device model and is best-effort. "
                + "Strict skips pictures and GIFs it cannot verify. " + manual + " " + modes
        }
        return "Picture screening needs Apple Intelligence. Strict skips new pictures and GIFs while screening is "
            + "unavailable. " + manual + " " + modes
    }
}
