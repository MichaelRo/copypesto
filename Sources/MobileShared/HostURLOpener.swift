// SPDX-License-Identifier: MIT
import os
#if canImport(PestoExtensionCore)
import PestoExtensionCore
#else
import PestoCore
#endif
import UIKit

/// Opens Pesto's own `pesto://` links from an iOS app extension (ADRs 0021, 0022). `NSExtensionContext.open` does
/// nothing in a keyboard and may be unsupported in other extensions, so the host application is located along the
/// responder chain and called via public `UIApplication.open(_:options:completionHandler:)`, never a string selector.
@MainActor
public enum HostURLOpener {
    private static let logger = Logger(subsystem: AppIdentity.logSubsystem, category: "HostURLOpener")

    /// Opens `url` if its scheme matches `AppIdentity.urlScheme`. Returns `false` when the scheme is refused or no
    /// `UIApplication` exists on the responder chain. Always invokes `completion` on the main actor when supplied.
    @discardableResult
    public static func open(
        _ url: URL,
        from start: UIResponder,
        completion: (@MainActor (Bool) -> Void)? = nil
    )
    -> Bool {
        guard url.scheme?.lowercased() == AppIdentity.urlScheme else {
            logger.error("Refused non-Pesto handoff URL scheme from extension")
            completion?(false)
            return false
        }
        var responder: UIResponder? = start
        while let current = responder {
            if let application = current as? UIApplication {
                application.open(url, options: [:]) { opened in
                    if !opened {
                        logger.warning("Pesto did not open \(url.absoluteString, privacy: .public)")
                    }
                    if let completion {
                        Task { @MainActor in completion(opened) }
                    }
                }
                return true
            }
            responder = current.next
        }
        logger.warning("No application on the responder chain to open \(url.absoluteString, privacy: .public)")
        completion?(false)
        return false
    }
}
