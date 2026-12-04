// SPDX-License-Identifier: MIT
enum DataCardCopy {
    static let closingNote =
        "Nothing leaves this Mac until you set this up. Clips with secrets stay out unless you choose."

    static let syncLead = "Deleting a clip on one device deletes it on all."
    static let syncCaption = "Sync keeps the devices where you turn it on matching. It is not a backup."
    static let noBackupNote = "This Mac has no backup. Set Up Backup\u{2026} keeps a copy you can restore from."

    static func showsNoBackupNote(syncOn: Bool, backupOn: Bool) -> Bool {
        syncOn && !backupOn
    }

    static func backupSentence(isConfigured: Bool) -> String {
        if isConfigured {
            return "One encrypted file, rewritten about an hour after the last change. A backup never changes " +
                "another Mac."
        }
        return "Keeps one encrypted file of your clips, collections, snippets and settings; restore it on any Mac. " +
            "Turning it on asks for a folder and a way to unlock the file first. A backup never changes another Mac."
    }
}
