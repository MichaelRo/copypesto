// SPDX-License-Identifier: MIT
import Foundation

public enum SetupPlatform: Sendable {
    case mac, iPhone, iPad
}

public enum SetupChoice: String, CaseIterable, Sendable {
    case openShelf, launchAtLogin, accessibility, pasteAccess, updateChecks
    case historyLock, linkPreviews, remoteCopies, screenSharing
    case retention, backup, sync
    case addCopiesOnOpen, keyboardAndAutoFill, keyboardSavesAutomatically
}

public enum SetupSection: Sendable {
    case start, privacy, history, capture, otherDevices
}
