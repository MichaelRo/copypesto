// SPDX-License-Identifier: MIT
import Foundation

/// Formats exported filenames and writes owner-only temporary files in `$TMPDIR` for Paste/Copy as File and Share
/// sheet actions (`pesto-drag-*` folders are swept on Quit, History Lock, Clear History, and launch). Finder drags use
/// `NSFilePromiseProvider` (`CardDragPayloadBuilder`) directly without staging through `$TMPDIR`.
public enum DragFile {
    public static let folderPrefix = PestoTempFolders.dragPrefix

    public static func fileName(title: String?, date: Date, fileExtension: String) -> String {
        let prefix = fileExtension == "txt" ? "Pesto clip" : "Pesto picture"
        return "\(ImageExport.baseName(title: title, date: date, untitledPrefix: prefix)).\(fileExtension)"
    }

    public static func fileExtension(for type: ClipboardType, mimeType: String?) -> String {
        switch type {
        case .image:
            mimeType.map { ImageExport.fileExtension(forUTI: $0) } ?? "png"
        case .text, .code, .url, .color, .file:
            "txt"
        }
    }

    /// Writes `data` as `name` in a fresh folder under `directory` and returns the file, or nil when it cannot be
    /// written. Pass `itemID` so deleting that clip sweeps only its own temp folders without disturbing active drags
    /// or shares of other clips.
    public static func write(
        _ data: Data,
        named name: String,
        forItemID itemID: UUID? = nil,
        in directory: URL = FileManager.default.temporaryDirectory
    )
    -> URL? {
        let folder = directory.appendingPathComponent("\(folderPrefix)\(UUID().uuidString)", isDirectory: true)
        do {
            try FileManager.default.createDirectory(
                at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
            )
            let file = folder.appendingPathComponent(name)
            try PrivateFile.write(data, to: file)
            if let itemID { PestoTempFolders.trackDragFolder(folder, forItemID: itemID) }
            return file
        } catch {
            PestoTempFolders.remove(folder)
            return nil
        }
    }

    /// Immediately sweeps all `pesto-drag-*` folders from `directory` without touching active Quick Look previews.
    public static func sweepAll(in directory: URL? = nil) {
        PestoTempFolders.sweepAllDragFolders(in: directory)
    }
}
