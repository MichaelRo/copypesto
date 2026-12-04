// SPDX-License-Identifier: MIT
import Foundation

/// Where each app sends a person for the other one: the iPhone and iPad app's App Store listing and the Mac download.
/// Both are links the person opens in the browser or the App Store; Pesto fetches neither (ADR 0106).
public enum CompanionApps {
    public static let iPhoneAppStore = url("https://apps.apple.com/app/id6836985597")
    public static let macDownload = url("https://copypesto.net/")

    private static func url(_ string: String) -> URL {
        URL(string: string) ?? URL(fileURLWithPath: "/")
    }
}
