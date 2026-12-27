// SPDX-License-Identifier: MIT
import Foundation

/// The banner that tells a person their history is not being saved, because the store on disk would not open at launch.
public enum StorageNotice {
    public static func message(hasStorage: Bool, isOnDisk: Bool, isOutOfSpace: Bool = false) -> String? {
        guard hasStorage, !isOnDisk else { return nil }
        if isOutOfSpace {
            return "Pesto couldn\u{2019}t open your history because your disk is full, so this session is not saved."
        }
        return "Pesto couldn\u{2019}t open your history, so this session is not saved. Clips are lost when you quit."
    }

    /// True when the error chain reports an out-of-space failure (`NSFileWriteOutOfSpaceError` or POSIX `ENOSPC`).
    public static func isOutOfSpaceError(_ error: any Error) -> Bool {
        var current: NSError? = error as NSError
        var depth = 0
        while let err = current, depth < 8 {
            if err.domain == NSCocoaErrorDomain, err.code == NSFileWriteOutOfSpaceError { return true }
            if err.domain == NSPOSIXErrorDomain, err.code == Int(ENOSPC) { return true }
            current = err.userInfo[NSUnderlyingErrorKey] as? NSError
            depth += 1
        }
        return false
    }
}
