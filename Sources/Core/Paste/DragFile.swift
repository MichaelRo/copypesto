// SPDX-License-Identifier: MIT
import Foundation

/// A clip dragged to the Desktop or a Finder window has to arrive as a file: those drops take files and file promises,
/// not the data representations a text field or an editor accepts. The file is written when the drop asks for it, owner
/// only, in a folder tracked per item ID and swept on clip deletion, short TTL, Quit, History Lock, and launch.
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

    /// Removes a specific `pesto-drag-*` folder after a short grace period so receiving apps can finish copying the
    /// file while avoiding indefinite plaintext persistence in `$TMPDIR` (ADR 0002).
    public static func scheduleCleanup(
        of fileURL: URL, forItemID itemID: UUID? = nil, after delay: Duration = .seconds(60)
    ) {
        let folder = fileURL.deletingLastPathComponent()
        guard folder.lastPathComponent.hasPrefix(folderPrefix) else { return }
        Task.detached(priority: .utility) {
            try? await Task.sleep(for: delay)
            PestoTempFolders.remove(folder)
            if let itemID { PestoTempFolders.untrackDragFolder(folder, forItemID: itemID) }
        }
    }

    /// Immediately sweeps all `pesto-drag-*` folders from `directory` without touching active Quick Look previews.
    public static func sweepAll(in directory: URL? = nil) {
        PestoTempFolders.sweepAllDragFolders(in: directory)
    }
}
