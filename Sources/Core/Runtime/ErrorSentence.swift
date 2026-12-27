// SPDX-License-Identifier: MIT
import Foundation

/// What an error may say to a person. The system's own errors come with a sentence; a Swift error without one reads
/// "The operation couldn\u{2019}t be completed. (SyncError error 0.)", which is never shown.
public enum ErrorSentence {
    public static func readable(_ error: any Error) -> String? {
        if let localized = (error as? any LocalizedError)?.errorDescription { return localized }
        let bridged = error as NSError
        let spoken = [NSCocoaErrorDomain, NSPOSIXErrorDomain, NSURLErrorDomain, NSOSStatusErrorDomain]
        return spoken.contains(bridged.domain) ? bridged.localizedDescription : nil
    }

    public static func joined(_ lead: String, _ error: any Error) -> String {
        [lead, readable(error)].compactMap(\.self).joined(separator: " ")
    }
}
